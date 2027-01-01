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

- [x] Define standalone module architecture, file layout, versioned TypeScript interfaces and input/output/CLI contract (section 13).
- [ ] Create standalone TypeScript package in `solver/`, with an offline build/test workflow on Node.
- [ ] Implement synthetic questionnaire/vector fixtures, cosine similarity, deterministic input validation and feasible partition representation.
- [x] Define the BCC v1 reference weights, scaling, edge cases and benchmark configuration in this roadmap.
- [ ] Implement and test the full recomputation reference scorer exactly against the documented contract.
- [ ] Unit-test all three terms, including examples showing why coverage and redundancy cannot be represented as independent pairwise fit.

### Session 2 — Oracle and exact branch-and-bound

- [x] Define independent exhaustive enumeration, symmetry rules, leaf counts, numeric truth and golden fixtures (section 11).
- [ ] Implement exhaustive enumeration for tiny pools, canonicalizing team symmetry.
- [ ] Implement branch-and-bound with a simple, provably admissible initial bound.
- [ ] Compare exact scores with the brute-force oracle on tiny deterministic cases, including infeasible and constrained inputs.
- [ ] Validate the documented bound against independently enumerated feasible completions (section 11.4).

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

- [x] Define reference hybrid phases, deterministic branching/frontier, bound scheduling and per-benchmark work budgets (section 12).
- [ ] Use seeded feasible solutions to warm-start exact/certified search, preserving admissibility of every bound.
- [ ] Create reproducible synthetic benchmark cases for 24, 100 and 500 people with fixed input, seed, objective parameters and explicitly documented team sizes/constraints.
- [ ] Record objective, lower/upper bound, certified gap, runtime, iteration/node counts and termination reason.
- [ ] Profile scoring and bound evaluation; improve the measured bottlenecks without sacrificing correctness.

### Session 6 — Verification, documentation and evidence

- [x] Define the correctness gates and test strategy for optimality, bounds, incremental scoring, interruption and reproducibility (section 11).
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
- Commit the generated vectors or a canonical serialization hash, generator version, parameters and expected score fixtures. Freeze the benchmark datasets before optimization tuning. Record deterministic node/move budgets, time limits, machine/runtime versions and termination reason in every report. The reference annealing move budgets are fixed in section 10.3 and the branch-and-bound logical work caps and optional operational time guards in section 12.5. Freeze these before comparative runs; any tuning is a separately versioned experiment.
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

## 11. Independent brute-force oracle and verification strategy (reference v1)

This is the test contract for Sessions 1–6. Correctness gates come before performance targets. The oracle is a deliberately slow, independent implementation for tiny instances, not a second optimized solver. It must never use a production bound, incremental cache, annealer, pruning decision or production symmetry helper to decide which partitions to evaluate.

### 11.1 Exhaustive partition enumeration

Inputs: validated synthetic response vectors with unique integer IDs; fixed team capacities >= 2 summing to N; the versioned BCC v1 parameters; and optional declarative constraints. Reject malformed inputs separately from valid but infeasible requests. The reference oracle handles N <= 12 by default; larger runs require an explicit override and work budget. A stopped oracle is incomplete and cannot certify the optimum or infeasibility.

For interchangeable, unlabeled teams, maintain a multiset of remaining capacity values. Anchor each next team on the smallest remaining ID and enumerate every distinct remaining capacity and every combination of the other m-1 members in lexicographic order. Remove those members and one occurrence of the chosen capacity; recurse; restore state on return. At a terminal node validate all constraints from scratch and score the partition from scratch. Do not use score-based pruning. If constraints refer to team identities, roles or noninterchangeable slots, use a separate labeled-slot enumeration: select the next fixed slot and enumerate all combinations of its capacity from the remaining IDs, then check the declarative constraints at leaves. Do not remove label permutations unless the relevant constraints are invariant under them.

```text
visit(remaining, capacityMultiset, teams):
    if remaining is empty:
        assert capacityMultiset is empty
        if independently_feasible(teams):
            record(full_reference_score(teams), canonical_copy(teams))
        return
    a = smallest(remaining)
    for m in sorted_distinct(capacityMultiset):
        for S in combinations(remaining without a, m-1):
            T = {a} union S
            visit(remaining without T, capacityMultiset minus one m, teams + T)

visit(sorted_ids, capacities, [])
```

Proof: in every feasible unlabeled partition exactly one team contains the smallest remaining person. Its size is one of the remaining capacity values and its other members form exactly one enumerated combination. Removing that uniquely determined team yields the same problem on a smaller pool. Induction proves coverage and uniqueness; selecting each distinct size only once removes only interchangeable labels. Leaf filtering retains every feasible partition, including optima, without relying on the solver's constraint logic.

For the unconstrained case with c_m occurrences of size m, the expected number of leaves is N! / (product_t m_t! * product_m c_m!). For labeled slots omit the c_m! factors. Check this count, the uniqueness of canonical keys, and complete ID coverage before trusting scores.

| Fixture capacities | N | Unlabeled leaf count |
| --- | ---: | ---: |
| [2,2] | 4 | 3 |
| [2,2,2] | 6 | 15 |
| [4,4] | 8 | 35 |
| [2,4,4] | 10 | 1,575 |
| [4,4,4] | 12 | 5,775 |

Record total visited leaves, feasible leaves, status (complete/incomplete/infeasible), best ordinary score and canonical partition, exact score or conservative interval, and all tied optima when exact equality is decidable. Canonicalize only interchangeable teams; preserve labels otherwise. For ordinary-score ties apply the lexicographic policy of section 10.4; never use a tolerance to declare a mathematically exact tie. On a complete valid request with zero feasible leaves, return proven infeasible with no fabricated score or gap.

### 11.2 Independent scorer and numeric truth

Place the oracle and direct scorer in test-only modules (e.g., solver/test/oracle/). The oracle directly loops over raw integer responses, all unordered team pairs and all eight dimensions, deriving q, each cosine, coverage maxima and mean-load penalties afresh according to section 2.2. No production pair matrix, histogram, cached maxima, score delta, upper-bound helper or feasibility validator may be imported. Shared input types and the explicitly versioned constants are acceptable; independently verify those constants against literal golden fixtures. Test ordinary floating-point agreement using abs(a-b) <= 1e-10 + 1e-10 * max(abs(a),abs(b)); integer state, counts and canonical keys require exact equality.

Use two numeric tracks:

- **Exact rational fixtures:** equal integer norm squares (e.g., every response is +2 or -2), or pairs whose norm-product square roots are exact integers. Compute cosines, q, caps, saturation and all terms as BigInt rational numbers. Compare rational scores by cross multiplication and test exact ties and pruning boundaries without floating-point tolerances.
- **General integer fixtures:** independently construct rational enclosures of cosine. For raw response vectors let a=sum r_i*r_j, b=sum r_i^2 and c=sum r_j^2 (b,c>0). With integer precision scale Q=10^p, let h=floor_sqrt(b*c*Q^2). Then h/Q <= sqrt(b*c) <= (h+1)/Q; when h^2=b*c*Q^2 use equality. Evaluate a divided by these positive endpoints with sign-aware ordering. Apply the affine similarity transform and exact rational coverage/redundancy; sum weighted rational interval endpoints. Start with p=24, refine deterministically by 16 decimal digits up to p=96 if comparison is unresolved. Never round an unresolved comparison into an exact optimum. This test oracle is independent of production interval implementation and not a requirement that production use the same precision.

For every feasible leaf record [l(P),u(P)]. Exhaustive enumeration yields L_oracle=max_P l(P), U_oracle=max_P u(P). A candidate is proven globally optimal if exact rational comparison establishes it, or its lower endpoint dominates the upper endpoints of all other feasible candidates (equality allowed). If intervals overlap and exact equality is not established, report the remaining interval and ambiguity; refinement alone cannot always resolve true ties. Compare production L/U against independent rational scores on exact fixtures, and compare against refined oracle enclosures on general fixtures. A production inequality is disproved when the reference enclosure proves the violation; overlapping intervals at the boundary are inconclusive unless exact comparison or a separately justified enclosure test settles them. Do not use oracle interval endpoints as exact values.

### 11.3 Golden fixtures and generated cases

Commit raw fixture data, version, expected exact rational scores or independent reference enclosures, and canonical serialization/hash before tuning. Use separate synthetic correctness and benchmark data; never include real questionnaires or personal information.

Minimum hand-derived cases:

- Four people, capacities [2,2]: two all-+2 response vectors and two all--2 vectors. A positive-only team has (C,V,R)=(1,1,1), BCC=3/5; a negative-only team has (1,0,0), BCC=1/2; a mixed team has (0,1,0), BCC=3/10. The unique unlabeled optimum has score 11/10 and the other two partitions have 3/5. This detects sign, scaling, averaging and global-sum errors.
- Four identical all-+2 vectors: all three partitions tie at 6/5; test canonical output and exact equality. Four identical all--2 vectors: all three tie at 1.
- Identical, opposite, orthogonal, mixed-norm and sparse nonzero vectors; coverage below/above cap, redundancy inactive/active, unique and tied maxima, zero pair similarity, unequal team capacities, one team and last slot. For baseline integer q, the decimal cap 0.80 cannot occur as q exactly; use q=25/32 and 26/32 as adjacent cap cases. Test average-load saturation exactly where representable (e.g., 3/5 for a size-5 team with integer loads totaling 96/32), and use a direct rational component fixture for exact cap equality.
- Pair exclusions, must-link constraints, fixed assignments and role quotas when supported: cases with exactly one feasible solution, several, and none. Validate labeled versus unlabeled cases explicitly. Unsupported constraint types must fail explicitly, not be ignored.
- Reject duplicates, missing/non-finite/out-of-domain response values, zero norm, invalid capacity, inconsistent constraints and zero/invalid PRNG seeds. Distinguish malformed, proven infeasible and no feasible solution found within a budget.

Reference generated suite: 32 fixed seeds 1..32, using the section 5 dataset generator independently verified against literal PRNG vectors, for N=4/6/8; additional seeds 41..48 at N=10/12 for mixed capacities and mixed norms. Add paired exact rational fixtures with ±2 responses. Keep regression cases discovered by failures as committed fixtures. Use deterministic seeds and print the fixture hash and seed on failure; no ambient randomness. The 12-person suite may run in a separate exhaustive tier, not be silently skipped.

### 11.4 Optimality, admissibility and interruption tests

1. Run branch-and-bound with no warm start and with a separately verified warm start. On each tiny feasible fixture compare the production partition's independent score against the oracle optimum. Require exact agreement on decidable rational cases, enclosure-supported optimality or explicitly reported residual interval on general cases. Validate membership, constraints and score of every returned incumbent; check exhaustive infeasible cases. Do not require identical optimal partitions unless the solver promises the same canonical tie rule: pruning on U_node <= L can legitimately discard tied optima.
2. Enumerate reachable partial assignments independently, without production pruning or symmetry restrictions, by assigning sorted IDs to nonfull labeled slots. At each selected state retain assigned sets, remaining IDs and capacities. Use a separate residual labeled-slot completion enumerator (combinations of each remaining capacity, preserving assigned members and checking constraints at leaves). Exhaustively test every such state for N<=8 on the designated golden fixtures and seeds 1..4; for the larger tiny suite test the root, complete leaves and at least 64 deterministic partial states per fixture (or all if fewer), including constrained cases and unequal sizes. Include alternative assignment orders/non-prefix states as targeted fixtures. No feasible completions means the admissibility assertion is vacuous, not that the bound itself proves infeasibility.
3. For every independently scored feasible completion P, require each implemented C0/C1/C2 upper bound >= C_sum(P), each V0/V1/V2 upper bound >= V_sum(P), each R0/R1/R2 lower bound <= R_sum(P), and each combined U_node >= BCC(P). Check separately against exact rationals or independently refined enclosures per section 11.2. Log node assignments, residual capacities, component bound, violating completion, score interval, implementation/version and seed on failure. Test complete-node equality in exact arithmetic or conservative enclosure containment. Test claimed bound dominance only where mathematically guaranteed (including min/max tightening); do not assume every raw relaxation dominates every other one.
4. Instrument pruning: for every deliberately inspected pruned tiny node, enumerate all feasible completions and prove none exceeds the certified incumbent used at that pruning instant. Test equality, close-but-strict differences, negative/zero synthetic score contracts and outward rounding. Include incompatible component extrema, competing candidates and relaxed constraints. Mutation tests must catch an unsafe prune caused by a reversed comparison or a missing upper enclosure.
5. Force deterministic interruption at node budgets 0, 1, 2, 5, 20, 100 and at defined checkpoints inside parent expansion, including immediately before all children are retained. Assert that the independently scored incumbent is feasible, L is a valid lower endpoint, U is a valid global upper endpoint, and L<=OPT<=U on exact fixtures; do not treat absent incumbent as zero. Verify that every unexplored feasible leaf is covered by a retained frontier or parent bound or a valid dominance proof. Verify pending numeric leaf enclosures remain represented. At fixed budget prefixes of the same deterministic run, retained certified L cannot decrease; U need not be monotone unless explicitly intersected with prior valid global bounds. Test gap arithmetic at equal/unequal/zero L, negative L where permitted and interrupted/no-incumbent states. No fabricated finite gap.

### 11.5 Incremental scoring differential tests

For each feasible partition of the N<=8 golden suite, enumerate every unordered cross-team person pair. For each swap, independently construct a copied swapped partition and fully rescore from raw responses; assert preview delta equals the difference between full scores and per-team C/V/R deltas match. Test commit and rejection on separate copies. Assert both affected teams' pair sums, exact load numerators, histogram bins, counts and maxima, capacities, reverse map and global cached score agree with independently rebuilt state. Unaffected teams remain unchanged. Reject invalid/same-team moves according to the API contract; invalid and rejected moves must not mutate any state. Confirm swap-back restores membership and all exact stats bit-for-bit, and ordinary scores within tolerance.

Run stateful sequences of 10,000 attempted swaps for each of seeds 1..8 on at least the [2,4,4] and N=24 reference fixtures. Use separate deterministic test RNG/decision stream; exercise commit, reject, invalid proposals where constraints apply, deliberate inverse swaps, unique maximum removal, ties, equal bins, cap/saturation crossings and unchanged-score swaps. Compare after every step, not only after accepted moves; verify the periodic rebase at attempts 1,024, 2,048, etc., and final rebase. Inject a corrupt tally to ensure the verifier detects it. For N=100/500 run fixed 2,048-attempt diagnostic traces with full independent comparison at each attempt in the extended tier; production reference runs retain their section 9 schedule. Record first divergence and replayable prefix. Validate best candidate by independent certified rescoring, never by cache agreement alone.

### 11.6 Seeded reproducibility and annealing behavior

- Golden PRNG: for seed 1, first five xorshift32 outputs must be 270369, 67634689, 2647435461, 307599695, 2398689233. Test unsigned high-bit handling, rejection-sampling boundaries using scripted draws (including n=1, n non-divisor of 2^32-1, and a value in the rejected tail), open uniforms, Fisher-Yates and cross-team index mapping for mixed capacity. Reject invalid seeds before coercion. Check that rejected proposals and neutral/uphill moves still consume the prescribed uniform draw.
- Script delta and uniform inputs to test uphill, neutral, downhill accepted/rejected and exact acceptance threshold behavior. Verify geometric cooling endpoints, monotonic decrease, positive temperature and attempted-proposal indexing. Test one-team return, budget and deterministic cancellation. Separate initial-construction failure from proof of infeasibility.
- Compare optimized annealing to a tiny reference transition loop using full recomputation instead of deltas, with identical scripted proposals and uniforms far enough from floating-point decision boundaries to establish expected transitions. For near-boundary cases compare the decision to the documented numeric policy, not an unjustified bit-for-bit full/delta score equality.
- Run the full section 10 budgets twice in fresh Node processes for each of N=24,100,500 with the same input bytes, version, parameters, seed and pinned runtime. Compare canonical partition, numeric output, proposal/acceptance counters, attempted budget, termination reason, final RNG state and deterministic SHA-256 trace of canonical event records. Include initialization permutation and per-attempt index, proposed slots, feasibility, accept decision, RNG state and score evolution in the trace; define numeric serialization and ordering, excluding timing. Use built-in node:crypto. Require exact same-process/runtime repeatability; no cross-runtime bitwise promise. For different seeds verify the RNG streams against their expected vectors and report results separately; do not demand different optimal scores or partitions.
- Verify the retained best independently scored value is not worse than the initial value, record updates do not decrease it, and counters reconcile (attempts=feasible+invalid; feasible=accepted+feasible-rejected; downhill accepted <= accepted). Verify constraints after every accepted move on tiny traces. Cancellation at a fixed attempt count must reproduce the same completed prefix, while time-driven cancellation is reported separately.

### 11.7 Test tiers, evidence and acceptance gates

Use plain TypeScript and Node's built-in node:test and node:assert/strict; no database, container, network or external runtime library. Implement standalone scripts in solver/package.json (proposed names: test, test:exhaustive, test:repro, bench) with a pinned Node version and a documented offline TypeScript execution/build path. Suggested directories: test/unit, test/oracle, test/bounds, test/incremental, test/annealing, test/fixtures. Keep the independent oracle out of the production solver dependency graph.

| Tier | Required checks | Gate |
| --- | --- | --- |
| Unit / fast | Golden scores, validation, enumeration counts, PRNG, acceptance, bounded tiny oracle, swap/cache invariants | Every change; zero failures |
| Exhaustive | N<=12 exact/enclosed truth, partial-node component bounds, prune and interruption audit, long differential swap traces | Before merging search/scoring changes |
| Reproducibility | Two fresh-process reference runs per benchmark, full deterministic output/trace comparison, fixed-prefix cancellation | Before publishing comparative results |
| Benchmarks | Frozen 24/100/500 fixtures, verified feasible incumbents, actual certified L/U/gap and runtime/work counters | Release evidence; report missed targets |

Retain a machine-readable test/benchmark report with commit, fixture hash, objective/PRNG version, Node/TypeScript versions, configuration, counts, pass/fail/inconclusive status, seeds, work budgets, wall time and first failing counterexample. Report numeric ambiguities explicitly; an inconclusive mandatory certification check is not a pass. Record representative test mutations (drop a leaf, flip redundancy sign, undercount a maximum, change PRNG draw order, discard interrupted parent, prune with ordinary score) and verify affected tests fail. Fix any correctness defect before tuning. Timing comparisons are observational, not brittle CI thresholds.

The mathematical admissibility proofs in section 3 and conservative arithmetic remain necessary; even exhaustive testing on small fixtures is not a proof for every input. A successful oracle run at N=12 is not a proof for N=24, and a successful annealing run is not a certificate at any N. Only the actual independently valid certificate counts toward the benchmark targets of 0%, <5%, and <10%. If interval uncertainty prevents literal zero, report the achieved enclosure/gap rather than relabeling it exact.

**Status:** oracle enumeration, test fixtures, verification tiers and numeric acceptance rules are specified here; implementation, execution of the production test suite, benchmark results and certification are pending.

## 12. Hybrid search, branching and deterministic work budgets (reference v1)

This section fixes the initial search policy for Session 5. The objective, fixture generation and conservative scoring rules from sections 2–3 remain unchanged. The 24-person run is an exact-search attempt, while the 100- and 500-person runs prioritize obtaining a useful certified gap within bounded work. All three use the same sound branch-and-bound algorithm. These budgets are engineering choices, not measured runtime or gap guarantees.

### 12.1 Hybrid architecture: primal first, certificate second

The reference pipeline is sequential and deterministic, not a race between threads:

1. Validate input and the configured constraints; freeze canonical IDs, capacities, fixture hash, objective and search configuration. Precompute ordinary and conservatively enclosed pair similarities, exact q loads, global dimension totals and immutable neighbor rankings. Construct a feasible initial partition using section 10.1. For constrained instances, failure to find a feasible initial partition is not a proof of infeasibility; branch-and-bound may proceed without L.
2. Initialize a valid root bound (at least 0.80*K as an outward-safe ceiling, even if a later budget prevents any additional bound evaluation). Run the full seeded simulated annealing policy in section 10 with the budget for that fixture. Preserve the best independently verified feasible candidate(s), not the final annealing state. Certify candidate scores from raw inputs using section 3.6. Set L to the maximum certified lower endpoint among those candidates. Retain the corresponding partition and its upper endpoint. Without a feasible candidate, L is absent, not zero; no finite relative gap is reported.
3. Initialize branch-and-bound at the empty assignment root with the annealing incumbent as a warm start. Do not restrict the search tree to that partition or its neighborhood. Use its immutable team memberships only as a branch-order hint. Compute the cheap root bound and, if necessary and budgeted, strengthen using section 12.4. A valid root bound remains available when the run is stopped early.
4. Search by the deterministic best-bound policy below. Every new independently feasible complete partition can raise L; update only when certified lower endpoints improve (ties use a stable canonical key). A pruned node must be infeasible by a sound check or have U_node <= L. Do not lower U because annealing converged, the incumbent improved, or an unverified heuristic suggests a narrow gap. A stronger L can make previously valid upper bounds dominated.
5. Stop only on a certified target, search exhaustion, a stated deterministic work/memory limit or an explicit operational interruption. Return a feasible certified incumbent when available, the actual conservative global bound, absolute/relative gap, and termination metadata. A partial run is a useful result only to the extent of its actual certificate. Proof of infeasibility requires complete coverage or a valid infeasibility proof, never an unsuccessful heuristic.

No adaptive restarts, branch-limited beam, random tie-breaks, time-based interleaving or additional hidden annealing in the reference run. A later experimental hybrid can invoke node-constrained annealing or deterministic greedy completions to improve L; these are strictly primal heuristics, must independently validate all constraints, and require separately versioned work budgets and tests. They must not remove branches or supply an upper bound.

### 12.2 Branching: fixed person scarcity and safe team symmetry

Represent a node as sorted assigned member sets A_t in fixed capacity slots, remaining IDs W, partial statistics, certified parent-capped bound and a stable path key. Use assign/unassign or immutable deltas internally; every live record must reconstruct its exact state independently of subsequent mutations.

Precompute a deterministic person priority from ordinary pair similarities. For N>1 let k_i=min(max_t(m_t)-1,N-1), and define affinity_i as the average of the k_i highest p(i,j), j!=i (sort by decreasing score then increasing ID, sum in that order). The smaller this value, the fewer strong nearby partners the person has; prioritizing scarce-fit people is a heuristic to expose poor choices early, not a statement about their actual aptitude. Sort increasing affinity_i then increasing numeric ID. Never use this statistic to eliminate a candidate or infer infeasibility. Given a single team, all assignments are forced; no annealing cross-team proposals are possible.

Reference baseline: select the first unassigned person in that fixed priority ordering. Optional supported constraints: first select the person with the fewest currently admissible team destinations (MRV), then break ties using the fixed priority. Count destinations after proven local compatibility/capacity checks and symmetry rules only. Filter destinations only if a partial assignment provably cannot be completed there; do not require a quota prematurely or exclude a candidate because its score is low. If a selected person has no legal destination, the node is infeasible. For constrained requests, arbitrary user-supplied predicates are not assumed symmetric: use only constraint types with a documented partial-feasibility rule, otherwise validate at leaves or reject unsupported constraints.

For the selected person, branch into every nonfull admissible team slot. For interchangeable unlabeled teams of the same capacity with identical constraint metadata, consider only the lowest-index empty slot in that equivalence class; always consider every distinct nonempty slot. Never merge slots of different capacities, labeled slots or different fixed-role/assignment metadata. If slot interchangeability cannot be proved, disable this reduction. The reference baseline has only capacity-based symmetry.

Proof: at any node, a complete feasible continuation assigns the selected person to exactly one allowed team. If that team is empty and interchangeable with another empty slot, permuting the two slots preserves the current partial assignment, capacity, constraints and objective, and gives a representative with the selected person in the first empty slot. By induction the full branch set covers at least one representative of every feasible unlabeled partition. With the fixed person order, exactly one first-use slot naming represents each equal-capacity unlabeled partition. MRV under additional constraints need only preserve a representative of each feasible partition; do not claim uniqueness without its own proof. No score-based branch truncation. When all slots are full, independently validate and certify the partition, then handle leaf dominance as in section 3.5.

### 12.3 Child ordering and global frontier selection

For person i and destination t, define an ordinary partial-score ranking increment using the **final** capacity m_t, not current team size. Let B_t=binom(m_t,2), b_td be the currently capped maximum, z_td the current sum of q values, and f_t the redundancy penalty from section 3.4. With D=8:

```text
delta_partial(i,t) =
    0.50 * sum_{j in A_t} p(i,j) / B_t
  + 0.30 * sum_d max(0, min(c,q(i,d))-b_td)/(D*c)
  - 0.20 * sum_d [f_t(z_td+q(i,d))-f_t(z_td)]/D
```

This is the change of the partial score if all still-missing contributions are provisionally zero. Future assignments can change the value, so it is a heuristic, neither a bound on the best completion nor a pruning criterion. For a warm-start hint, let overlap(i,t) be the number of current members of A_t who are teammates of i in the initial annealing incumbent; use zero when there is no reference incumbent. For label-specific constraints use the same membership-based hint without remapping incompatible slots.

Order eligible child destinations by decreasing overlap, decreasing delta_partial and increasing slot ID. Generate all children in that order. It gives incumbent-compatible paths first within a node, without assigning heuristic scores to U or discarding alternatives. Fix floating-point evaluation order; non-finite ranking values are implementation defects. No RNG during branch-and-bound.

Maintain a max-priority frontier, ordered by:
1. Greatest **certified** U_node (compare conservative represented numbers exactly, not approximate ties).
2. Greater assignment depth.
3. Earlier deterministic creation sequence (assigned in child order, root first).

This is best-bound search for maximization; the most optimistic live branch is examined first, with deeper continuations favored only when upper bounds tie. Stable child ordering can improve tie behavior without compromising coverage. Maintain a separate maximum over unresolved leaf upper endpoints and the incumbent interval, since those are not expandable frontier nodes. Nodes dominated by L can be removed immediately or lazily on pop, but must not consume a strong-bound token or expansion token after domination is established. Canonical tie outputs are not globally guaranteed if equality pruning discards an equally optimal partition; report the best retained representative.

### 12.4 Bound ladder and resource-aware scheduling

Each root or child checked receives a **cheap** bound: min(parent U, 0.80*K, weighted combination of C0, V0, R0 with the wide load interval [z_td,z_td+r_t], and cached R1 for equal team sizes). Use V0 summed over dimensions and teams; R1 is optional for unequal sizes (not valid unweighted there). The cheap bound is a valid certificate by section 3. Evaluate only if the inherited bound has not already proved domination. If budget prevents computing a child bound, do not add an uncertified child or lose its parent's coverage.

For an undominated popped nonterminal node that has not yet been strengthened, spend at most one strong-bound token to evaluate C1/C2, V1/V2, sorted-load R0 and R2 dual. Always cap by its cheap/inherited U; keep the strongest available valid C,V,R components, and the minimum of all valid combined upper bounds. The root follows the same policy (and may consume the first strong token). Compute in deterministic order C1, C2, V1, V2, sorted R0, R2; check domination after each completed conservative tightening. Skip the remaining work once U<=L. For R2, per dimension use lambda bracket [0, max_t max(0, 2*(u_td-s*m_t)/(m_t^2*(1-s)^2))], evaluate the dual at zero, high endpoint and 24 deterministic rational bisection midpoints (stop earlier for exact allocation equality or zero bracket). Retain the maximum downward-safe dual. The bracket covers the interval upper loads; any evaluated lambda is dual-valid, so an early stop or finite iteration count does not compromise admissibility.

Reinsert a strengthened undominated node once with its new bound, original creation sequence and a strengthened flag; on its next selection expand it without another strong pass. This restores best-bound priority after a bound reduction. When no strong tokens remain, expand using the valid cheap bound; skip strengthening for the remainder of the run. Terminal nodes are independently scored and certified rather than expanded/strengthened. If interruption happens during a strong pass, retain the previous bound or a fully evaluated valid tighter bound; incomplete numerical computations cannot certify.

Maintain lazy or incremental reusable statistics and sorted rankings. Cost per node varies greatly with N, residual capacities and arithmetic precision; token counts measure explicit algorithmic work, not equal wall time. Initially cache root/global invariants and use exact conservative arithmetic for bounds. Any future approximations must preserve the proof in section 3. The optional matching/global distinct-edge refinements are not part of the fixed v1 ladder; they require a separate version and admissibility tests.

### 12.5 Fixed reference budgets and stopping rules

The following caps apply to one deterministic run per frozen fixture. Annealing budgets retain section 10 values and seed 20270101. B&B uses no RNG. Stop at the first applicable hard limit or certified stopping condition; consuming all annealing attempts is required for comparable full reference runs (unless explicitly interrupted). Values are hypotheses to benchmark, not claims of measured speed, memory use or target attainment.

| Budget / target | N=24 (6 x 4) | N=100 (20 x 5) | N=500 (100 x 5) |
| --- | ---: | ---: | ---: |
| SA attempted proposals | 20,000 | 100,000 | 500,000 |
| B&B node checks (including root) | 1,000,000 | 100,000 | 10,000 |
| B&B expansion attempts | 250,000 | 10,000 | 500 |
| Strong-bound passes | 100,000 | 5,000 | 128 |
| Maximum live node records | 100,000 | 25,000 | 10,000 |
| R2 bisection steps per dimension per strong pass | 24 | 24 | 24 |
| Certified gap target | 0% | <5% | <10% |
| Optional operational wall-time guard (whole run) | 600 s | 300 s | 180 s |

Accounting:
- A **node check** is reserved for the root or each proposed destination child after symmetry reduction (including those determined infeasible/dominated immediately); it covers generation, the cheap bound if needed and terminal bookkeeping. Increment once before starting that work, even if interrupted. Local destination feasibility scans are deterministic and separately instrumented; they are not node checks. With a zero-node budget retain the trivial root ceiling and do not expand.
- An **expansion attempt** begins dispatching eligible destinations for a selected nonterminal node; count it once, including if the expansion is interrupted. Do not count preliminary heap pops, strengthening/reinsertion, or terminal scoring as expansions. Track heap pops, generated/check-completed nodes, terminal leaves, infeasibility and dominance prunes separately. Check remaining budgets before each atomic work unit; never exceed the configured count.
- A **strong pass** is reserved before starting any expensive sequence in section 12.4, even if it stops early. Exhausting strong tokens alone is not a reason to terminate; continue cheap-bound search. All other search limits may stop expansion. Report actual counts and remaining budgets, including work stopped mid-unit.
- The live record cap counts frontier, active parent and buffered child node records; use compact immutable paths/partial stats or reversible states, not a full duplicated N-by-K matrix for every node. Count unresolved numeric leaf descriptors against the same total cap; keep their maximum U even when refining/discarding a descriptor only if safely accounted for. If the next reservation would exceed capacity, stop with reason FRONTIER_LIMIT without dropping unexplored possibilities. The cap is a node-count guard, not a memory-bytes guarantee. Measure actual peak resident memory; an explicit memory guard may stop only at safe checkpoints.
- Operational wall-time guards are optional for normal interactive use, measured from start including precompute and SA, checked at deterministic safe checkpoints; they can interrupt earlier due to variable machine speed. They are **disabled** for deterministic work-budget/reproducibility comparisons, which use only the fixed logical caps. Record actual elapsed time and guard value/reason for interrupted runs; do not label time-truncated runs full reference runs or require identical time-dependent prefixes. For the 24-person exact attempt, continue a separately versioned larger deterministic budget if desired; budget exhaustion never means optimal.

Stop conditions (evaluate after every committed search transition and after SA): if L is absent, no gap target check is possible. If all feasible partitions are excluded by sound exhaustion with no incumbent/inconclusive pending leaves, report INFEASIBLE_PROVEN. If literal certified U=L, report OPTIMAL_CERTIFIED; otherwise a separately justified optimal partition proof with residual numeric interval is OPTIMAL_PARTITION_WITH_ENCLOSURE, not a 0% numeric gap. For N=100/500 stop on outward-safe relative gap strictly below 5/10 respectively, with valid finite L,U, reason GAP_TARGET_MET (equality with threshold does not qualify). At N=24 do not stop merely on a small positive epsilon. If all expandable nodes are exhausted but unresolved score enclosures remain, attempt deterministic precision refinement with the existing numeric contract and report NUMERIC_INTERVAL_REMAINING when unresolved; bound/leaf refinement must be bounded and conservatively accounted for. Use at most one leaf-refinement pass per terminal descriptor in reference v1, with precision scales p=24,40,56,72,88,96 when the implementation supports BigInt enclosures as in section 11.2, within the node-check token originally reserved for that terminal. For other certified numeric implementations freeze an equivalent bounded precision schedule before comparative runs. If a pending leaf is interrupted or remains inconclusive preserve its upper endpoint. Status and actual gap are separate fields. Other reasons: NODE_CHECK_LIMIT, EXPANSION_LIMIT, FRONTIER_LIMIT, TIME_LIMIT, MEMORY_LIMIT or CANCELLED. At simultaneous events apply proof/target/exhaustion before resource-limit reasons; for simultaneous resource limits use the order listed. A failure in validation or arithmetic is an explicit error, not a successful certificate.

### 12.6 Interruption-safe frontier invariant and pseudocode

At every safe checkpoint the unresolved feasible space is covered by the union of frontier nodes, active parent(s) and unresolved terminal leaf intervals, plus previously proven dominated nodes and verified feasible incumbent(s). During expansion the parent stays registered as a live bound until **all** children are accounted for (queued, independently certified/pruned or represented by pending terminal intervals). Children may inherit the parent's upper bound. If any limit interrupts a partially processed expansion, retain the original parent bound along with any safely committed child information. Overlap is conservative; either persist the deterministic next-destination cursor and avoid duplicate work on resume, or terminate with the parent bound and report no resumability in v1. Do not count partially expanded nodes as exhausted. Every current, replaced or completed feasible leaf not independently proven dominated must remain accounted for even if another candidate becomes incumbent.

```text
initialize root ceiling U0 and live root
run seeded annealing (section 10); certify incumbent L if feasible
check root / apply cheap bound if budget permits
while live frontier exists:
    compute global certificate and check stop conditions
    n = pop_best_bound()             # keep n registered while active
    if certified_dominated(n,L):
        discard n safely; continue
    if n is a complete partition:
        validate and certify leaf; update L if improved
        preserve any unresolved upper endpoint; retire n; continue
    if not strengthened(n) and strong_tokens_remain:
        reserve strong pass; tighten conservatively; mark strengthened
        if dominated(n,L): retire n
        else: requeue n
        continue
    reserve expansion attempt
    for t in ordered_eligible_destinations(n):
        reserve child/node check and record capacity before processing
        validate child, apply cheap bound or proven infeasibility
        if terminal: independently score, account leaf and improve L
        else if not dominated: enqueue child with valid U
        # interruption path retains n at its previous valid upper bound
    retire parent only after all destinations are accounted for
return independent incumbent, aggregate U, actual gap and termination
```

Terminal processing occurs within its reserved node-check unit; terminal nodes need not be queued if processed immediately. If interrupted before terminal certification, keep the parent (or a separately registered terminal record with inherited bound). Empty frontier plus no active parent is not by itself proof of exact equality: unresolved numeric intervals or lack of a feasible solution must be handled as above.

```text
U = max(L if available,
        incumbent_upper if available,
        max(frontier_bounds and active_parent_bounds),
        max(unresolved_leaf_uppers))
```

Ignore absent terms (not numeric zero). For an exhausted infeasible proof, report no objective interval or gap. In exact arithmetic every child bound <= its parent and every valid completed leaf is <= its inherited bound. Conservative upper endpoints may be intersected with the inherited bound. Intersect the aggregate upper bound with the previously certified global U when helpful (same fixed request); this makes reported U nonincreasing while L is nondecreasing. Check L<=U; inconsistent certified intervals are a defect requiring investigation, not silently clamped. No incumbent means report U only and relative gap unavailable. Round reported numeric bounds/gap outward; never use formatted/rounded display values for stopping decisions.

### 12.7 Verification and benchmark evidence

In addition to section 11:
- On tiny oracle fixtures, enumerate branch leaves with bounds disabled and compare canonical keys/counts to the independent oracle, including unequal sizes and labels. Test every symmetry elimination against a corresponding interchangeable permutation; disable it for labeled constraints. Compare with symmetry disabled. Verify MRV does not eliminate feasible destinations and branch order changes neither the feasible set nor certified optimum.
- Assert deterministic scarcity ranking, overlap/marginal ordering, heap selection, stable reinsertion and bound-stage token use with hand-computed traces, including ties, forced moves, no available destination, domination before/after strengthening and a zero-strong-token run. Test the rational dual bracket and zero/flat cases. Exercise every budget at 0/1 and exact limit, interruption mid-expansion/mid-bound/leaf, record-cap rejection and exhausted search. Compare global certificates against the oracle; verify no unmapped leaf and L<=OPT<=U throughout, and monotonicity of reported L/U for a fixed execution. An unavailable L is not zero.
- Repeat the hybrid reference runs in two fresh pinned Node processes with wall-time guards disabled; compare fixture hashes, canonical incumbent, represented L/U, gap, termination reason, work counters, deterministic frontier/branch trace hash and last safe state. Exclude elapsed time and memory measurements from exact reproducibility comparison. Seed affects SA only; tie-breaking in B&B is deterministic.
- Publish comparisons at identical fixtures and explicitly matched node/strong/frontier budgets: (A) SA-only primal result with gap unavailable unless paired with a separately valid root bound; (B) B&B without SA using the same feasible starting partition (or no incumbent); (C) reference hybrid; (D) optional cheap-only vs ladder. Record root cheap/strong U, SA initial/best/verified L, improvement from B&B, global U, actual gap, nodes/expansions/strong passes/prunes, per-bound time, peak frontier/resident memory, runtime and stop reason. At deterministic checkpoints record certificate evolution, not just final objective. If the targets are missed, report that fact and bottlenecks, then justify any new relaxation, branching rule or larger budget as a versioned experiment. Do not select a different fixture or seed to make results look better.

**Status:** hybrid integration, branching, bound scheduling, search budgets and termination policy specified; implementation, profiling, correctness validation and benchmark outcomes pending.

## 13. Standalone solver architecture, TypeScript API and I/O contract (reference v1)

This is the implementation blueprint for a new standalone package in `solver/`, beside the existing Angular/Supabase application. The application, its dependencies and database migrations remain untouched. The solver implements the frozen BCC v1 objective and search policies in sections 2, 3, 9–12. This section is a design contract, not evidence that these files or APIs already exist.

### 13.1 Package and dependency boundaries

Use TypeScript in strict mode, Node.js, ESM (`type: module`, NodeNext module/moduleResolution, target ES2022, explicit .js import specifiers), native typed arrays and Node built-ins only at runtime. Proposed initial toolchain: Node 22.16.0 and TypeScript 5.8.3; verify availability on the evaluation desktop before locking the exact toolchain and record the actual versions. Use a separate package.json, package-lock.json, tsconfig files and .node-version; no root Angular build changes, monorepo tooling, Deno, Docker, database, HTTP server, UI, LLM, native optimization library or external service. TypeScript and @types/node are development-only dependencies with exact versions pinned in the solver lockfile. Initial development dependency provisioning requires a permitted local cache or installation; after that the build/test/run workflow is offline. Compiled JavaScript runs on Node without node_modules runtime packages. Do not vendor dependencies or generated artifacts into the source submission.

Use pure/deterministic core functions and explicit data ownership. The API boundary validates unknown input, copies and normalizes it once, then creates a run-scoped context with no shared mutable global state. Search owns mutable state, never mutates the caller's input, and emits copied immutable snapshots. No singleton RNG, implicit clocks or filesystem access inside objective, bounds or branching. Reusable immutable pair matrices can be shared within one run; incremental caches and frontier state are not shared across concurrent runs. Node built-ins for I/O, hashing, process clocks and worker orchestration belong at the boundary. A monotonic clock is injected only for optional interruption and observation, never for deterministic ranking or cooling.

Dependency direction (arrows mean imports, not runtime control flow):

```text
cli / bench -> api/solve -> hybrid, validation, reporting
hybrid -> annealing, bnb, incumbent, objective, certificate
annealing -> incremental, rng, constraints, objective, incumbent
bnb -> branch/frontier/budget, bounds, constraints, incumbent, certificate
incremental -> objective/features, domain
bounds -> objective/features, numeric, domain
certificate -> numeric, independent-from-cache full certified scorer, domain
constraints / objective -> domain, numeric as needed
numeric / rng / domain -> no upstream imports
test/oracle -> raw fixture + literals/spec; never production scoring/bounds/search helpers
```

The production certified scorer is independent of incremental caches, and the test oracle is independently implemented even from the production certified scorer. Avoid a dependency cycle between the incumbent store and annealing/B&B: pass a candidate and certificate into the store, never let the store call a search engine.

### 13.2 Proposed file structure

```text
solver/
  package.json               # private package, ISC if consistent with repo license
  package-lock.json          # reproducible dev dependency lock
  .node-version              # exact validated Node version
  .gitignore                 # dist/, node_modules/, local reports
  tsconfig.json              # strict shared compiler options
  tsconfig.build.json        # src -> dist/src, declarations for public API
  tsconfig.test.json         # src/test -> dist/test-build, separate compiled tests
  README.md                  # setup, API, CLI and link to root ROADMAP
  schemas/
    solve-request.v1.schema.json
    solve-outcome.v1.schema.json
  src/
    index.ts                 # stable public exports
    domain/
      types.ts               # public versioned types, IDs, requests, outcomes
      constants.ts           # BCC v1 dimensionality, caps, rational weights
      partition.ts           # representations, canonicalization, ownership
      errors.ts              # structured validation/invariant error codes
    api/
      solve.ts               # validate, orchestrate, normalize results
      score.ts               # validated reference partition scoring API
      validate.ts            # unknown input -> normalized request or issues
    constraints/
      compile.ts             # supported declarative constraints -> indexes
      feasibility.ts         # full check, conservative partial checks
    numeric/
      rational.ts            # BigInt rational operations and exact comparison
      interval.ts            # conservative endpoints, arithmetic, refinement
      sqrt.ts                # integer square root / cosine enclosures
    objective/
      features.ts            # integer responses, exact q, ordinary pair matrix
      pair-intervals.ts       # conservative pair similarity endpoints
      full-score.ts          # ordinary score recomputation
      certified-score.ts     # full certified evaluation, no incremental caches
      incremental.ts         # team stats, reverse map, preview/commit/rebase
    bounds/
      compatibility.ts       # C0/C1/C2
      coverage.ts            # V0/V1/V2
      redundancy.ts          # R0/R1/R2, conservative dual
      ladder.ts              # parent cap, cheap/strong composition and tokens
    search/
      rng.ts                 # xorshift32, randBelow, shuffle
      budget.ts              # deterministic counters and reservation semantics
      incumbent.ts           # independently verified candidates, certified L
      annealing.ts           # section 10 proposals, acceptance and cooling
      branching.ts           # scarcity/MRV, symmetry and destination ordering
      frontier.ts            # stable max-heap, active parent and pending leaves
      branch-and-bound.ts    # best-bound loop with safe interruption
      hybrid.ts              # stage orchestration and target checks
    certificate/
      global-bound.ts        # aggregate frontier and incumbent upper endpoints
      gap.ts                 # exact/conservative relative and absolute gap
      verify.ts              # feasibility + independently rescored incumbent,
                           # internal certificate consistency checks
    reporting/
      canonical-json.ts      # stable normalization/serialization, BigInt codec
      hash.ts                # SHA-256 fixture/config/trace hashes
      report.ts              # result assembly, counters, diagnostics
    cli/
      main.ts                # parse flags, stdin/file, stdout/stderr
      worker.ts              # isolated run, cooperative cancellation
  bench/
    generate-fixture.ts      # frozen independent dataset seeds and parameters
    profiles.ts              # section 12 reference budgets for 24/100/500
    run.ts                   # SA/B&B/hybrid/cheap comparison harness
    fixtures/                # synthetic frozen fixtures and hash manifest
  test/
    fixtures/                # tiny synthetic cases, literal golden expectations
    unit/
    oracle/                  # independent exhaustive enumeration/reference score
    bounds/
    incremental/
    annealing/
    hybrid/                  # branching, frontier, budget and interruption audit
    contract/                # validation, CLI, schema and serialization roundtrip
    repro/                   # fresh-process trace/hash equivalence
  scripts/
    run-tests.mjs            # deterministic discovery of compiled Node tests
```

Filenames are the proposed target layout, not a request to implement every file in one session. Start with domain/numeric/validation/full scorer and oracle, then cheap B&B, stronger bounds, incremental SA, hybrid/CLI and benchmark evidence. Tests for each layer land with that layer. Keep sensitive/private fixture data out of the repo; do not copy the original questionnaire database.

### 13.3 Public TypeScript request and partition interfaces

The first public version is JSON-compatible, schemaVersion=1, objectiveVersion="bcc-v1", searchVersion="hybrid-v1" (the single frozen v1 policy also covers baseline-only modes). Version incompatible changes rather than silently reinterpret inputs. Integer IDs are opaque synthetic identifiers, not database IDs. The baseline accepts an arbitrary ordering of unique nonnegative safe-integer IDs, but all internal person priority uses normalized ascending IDs before the configured ranking. Team capacities are ordered, each >=2, summing to the number of people. Reference supported pool limit is 500; tiny instances are legal beginning at N=2. This limit is an initial contract, not a mathematical restriction.

```ts
export type PersonId = number;
export type SlotId = number;  // zero-based index into capacities
export type Response = -2 | -1 | 0 | 1 | 2;
export type SolverMode = "annealing" | "branch-and-bound" | "hybrid";
export type TeamMode = "unlabeled" | "labeled";

export interface PersonInput {
  readonly id: PersonId;
  readonly responses: readonly Response[]; // exactly 64, nonzero norm
  readonly roles?: readonly string[];     // optional synthetic role tokens
}

export interface PersonPair {
  readonly a: PersonId;
  readonly b: PersonId;
}

export interface FixedAssignment {
  readonly person: PersonId;
  readonly slot: SlotId;
}

export interface RoleQuota {
  readonly slot: SlotId;
  readonly role: string;
  readonly min: number;
  readonly max: number;
}

export interface ConstraintsInput {
  readonly mustLink?: readonly PersonPair[];
  readonly cannotLink?: readonly PersonPair[];
  readonly fixedAssignments?: readonly FixedAssignment[];
  readonly roleQuotas?: readonly RoleQuota[];
}

export type SlotPartition = readonly (readonly PersonId[])[];

export interface SearchBudgets {
  readonly annealingAttempts: number;
  readonly nodeChecks: number;
  readonly expansions: number;
  readonly strongPasses: number;
  readonly liveRecords: number;
}

export interface SearchConfig {
  readonly mode: SolverMode;
  readonly seed: number; // nonzero uint32, no implicit coercion
  readonly budgets: SearchBudgets;
  readonly boundPolicy: "cheap" | "ladder";
  readonly target: { readonly kind: "exact" } |
    { readonly kind: "relative-percent"; readonly threshold: number };
}

export interface SolveRequest {
  readonly schemaVersion: 1;
  readonly objectiveVersion: "bcc-v1";
  readonly searchVersion: "hybrid-v1";
  readonly people: readonly PersonInput[];
  readonly capacities: readonly number[];
  readonly teamMode: TeamMode;
  readonly constraints?: ConstraintsInput;
  readonly initialPartition?: SlotPartition;
  readonly search: SearchConfig;
}

export type CanonicalPartition =
  | { readonly mode: "unlabeled";
      readonly teams: readonly (readonly PersonId[])[] }
  | { readonly mode: "labeled";
      readonly teams: readonly {
        readonly slot: SlotId;
        readonly members: readonly PersonId[];
      }[] };
```

Semantics and normalization:
- The response array consists of eight ordered blocks of eight integer responses. No precomputed arbitrary vectors, pair scores, names, emails or natural-language attributes accepted in v1; derive all q and pair similarities internally. Reject any all-zero vector. Freeze weights/cap/saturation under bcc-v1, not additional mutable JSON fields.
- In an input SlotPartition, each list corresponds to the original capacity slot index; validate shape, uniqueness, completeness and constraints. The output uses a different canonical representation: members sorted numerically; for unlabeled teams sort by (capacity, lexicographic members), for labeled teams preserve slot identities in increasing slot order. Consumers must not treat unlabeled output order as a fixed slot mapping. Internal warm starts may keep slot order and canonical key separately.
- mustLink means two known different persons must share a team; cannotLink means they must occupy distinct teams. Compile must-link connected components for safe feasibility checks; do not accidentally prune a partial team merely because a must-link partner is still unassigned. fixedAssignments and roleQuotas refer to concrete slots and require teamMode="labeled" for nonempty slot-specific constraints. Quotas count people who possess the named role; one person may count toward different roles when explicitly listed. min/max are inclusive integers in [0,capacity]. Duplicate roles/pairs/quota keys/fixed person assignments are rejected, not interpreted via last-write-wins. Normalize pair order (min,max). Role tokens are nonempty synthetic ASCII identifiers (letters/digits/underscore/hyphen, max 64 chars); matching is case-sensitive. No speculative constraint type or executable predicate in v1. Unimplemented constraint support in an interim milestone must return UNSUPPORTED_CONSTRAINT instead of ignoring it. Empty constraints are the baseline benchmark. Logically contradictory but well-formed requests (e.g., must-link and cannot-link across the same component) are valid-but-infeasible, not malformed.
- Optional roles/constraints default to empty lists/object and are normalized consistently. If supplied initialPartition is invalid, reject it explicitly; for constrained annealing/hybrid without an initial partition, use only a documented deterministic feasible constructor when implemented. Otherwise skip the heuristic with a reported initialization status; hybrid/B&B can search from the root without an incumbent. SA-only returns no feasible solution found rather than proven infeasible. Unconstrained initialization uses section 10.1.
- Work caps are nonnegative safe integers (liveRecords >=1 for a solve request, even when nodeChecks=0; a zero-cap internal test may reject before allocating root). Annealing attempts 0 means skip proposals; one attempt uses T0; for B>=2 use section 10.3 exactly. Unused mode-specific budgets do not cause work; report zero actual use. Relative target threshold is finite and strictly positive, with strict below comparison; to request zero use kind="exact". An exact target requires literal certified gap zero for the benchmark target flag; a proven optimal partition with a positive numerical enclosure is separately reported. For reference 24/100/500 use the frozen profiles of section 12; user-provided budgets are custom runs. A pure SA mode never reports a certified search optimum based on its trajectory; it can provide only its feasible certified score unless an explicitly separate valid bound run supplies U.
- Validate from unknown with no implicit string-to-number conversions or ignored unknown keys. Reject malformed JSON, unsupported version, incomplete fields, nonfinite values, unsafe integers, duplicate IDs, invalid shapes or references. Report field paths using JSON Pointer (e.g., /people/2/responses/63), error code and safe message; do not echo personal data. Strict JSON duplicate object keys must be rejected in the CLI parser before normalizing (implement raw-key detection or a strict parser using no runtime dependency). Internal API objects cannot contain literal duplicate own keys; other duplicate semantic entries must be checked.
- Normalize accepted ID/role/constraint lists deterministically while preserving response array order, ordered capacities and the presence/value of the initial partition. Use canonical UTF-8 JSON without whitespace, lexicographically sorted object keys, semantically ordered arrays, and explicit normalized defaults. fixtureHash=SHA-256 of normalized people, capacities, team mode and constraints; requestHash=SHA-256 of canonical complete normalized request (including initial partition, mode and search settings). Runtime/build/version fingerprint is separate. No ambient environment, timing or path participates in fixture generation.

### 13.4 Output types and certificate semantics

Never serialize IEEE Infinity, NaN, undefined or raw BigInt. For public certificates, serialize exact rational endpoints even if a production interval engine uses fixed-point integers/other conservative arithmetic. The numerator and positive denominator are canonical base-10 integer strings, reduced by gcd; zero is "0"/"1" and no signs on denominators. Compare endpoints rationally; any user-facing decimal rendering is derived and outward-rounded, not used for certification.

```ts
export interface RationalJSON {
  readonly numerator: string;
  readonly denominator: string;
}

export interface ScoreInterval {
  readonly lower: RationalJSON;
  readonly upper: RationalJSON;
}

export interface ComponentScore {
  readonly compatibility: number; // sum of normalized team terms
  readonly coverage: number;
  readonly redundancy: number;
  readonly total: number;         // BCC sum at the v1 objective scale
}

export interface FeasibleIncumbent {
  readonly partition: CanonicalPartition;
  readonly ordinaryScore: ComponentScore;
  readonly certifiedScore: ScoreInterval;
}

export type Gap =
  | { readonly kind: "finite";
      readonly absolute: RationalJSON;
      readonly relativePercent: RationalJSON }
  | { readonly kind: "undefined-relative";
      readonly absolute: RationalJSON; readonly reason: "ZERO_LOWER_BOUND" }
  | { readonly kind: "unavailable";
      readonly reason: "NO_INCUMBENT" | "NO_GLOBAL_BOUND" | "INFEASIBLE" };

export interface CertificateSummary {
  readonly lower: RationalJSON | null; // incumbent lower endpoint, never fake 0
  readonly upper: RationalJSON | null; // GLOBAL upper bound, not incumbent.upper
  readonly gap: Gap;
  readonly proof: "none" | "gap-bounded" | "optimal-partition" |
    "optimal-exact-gap" | "infeasible-proven";
  readonly targetMet: boolean;
}

export type StopReason =
  | "OPTIMAL_CERTIFIED" | "OPTIMAL_PARTITION_WITH_ENCLOSURE"
  | "GAP_TARGET_MET" | "INFEASIBLE_PROVEN" | "NUMERIC_INTERVAL_REMAINING"
  | "NODE_CHECK_LIMIT" | "EXPANSION_LIMIT" | "FRONTIER_LIMIT"
  | "TIME_LIMIT" | "MEMORY_LIMIT" | "CANCELLED"
  | "ANNEALING_BUDGET_COMPLETE" | "NO_INITIAL_FEASIBLE_PARTITION";

export interface AnnealingStats {
  readonly initialization: "feasible" | "not-found" | "not-run";
  readonly initialScore: number | null;
  readonly currentScore: number | null;
  readonly bestScore: number | null;
  readonly attempted: number;
  readonly feasible: number;
  readonly accepted: number;
  readonly rejectedFeasible: number;
  readonly invalid: number;
  readonly acceptedDownhill: number;
  readonly finalTemperature: number | null;
  readonly finalRngState: number | null;
  readonly traceHash: string | null;
}

export interface BranchStats {
  readonly nodeChecks: number;
  readonly nodeChecksCompleted: number;
  readonly heapPops: number;
  readonly expansions: number;
  readonly strongPasses: number;
  readonly terminalLeaves: number;
  readonly prunedInfeasible: number;
  readonly prunedDominated: number;
  readonly symmetrySkipped: number;
  readonly peakLiveRecords: number;
  readonly frontierRecords: number;
  readonly activeParents: number;
  readonly pendingNumericLeaves: number;
  readonly rootCheapUpper: RationalJSON | null;
  readonly rootStrongUpper: RationalJSON | null;
  readonly traceHash: string | null;
}

export interface RunMetadata {
  readonly schemaVersion: 1;
  readonly objectiveVersion: "bcc-v1";
  readonly searchVersion: "hybrid-v1";
  readonly prngVersion: "xorshift32-v1";
  readonly fixtureHash: string;
  readonly requestHash: string;
  readonly buildId: string;
  readonly nodeVersion: string;
  readonly typescriptVersion: string;
  readonly normalizedSearch: SearchConfig;
  readonly wallTimeLimitMs: number | null;
}

export interface RunMeasurements {
  readonly elapsedMs: number;
  readonly peakRssBytes: number | null; // only if actually sampled
  readonly boundElapsedMs: Readonly<Record<string, number>>;
}

export interface ValidationIssue {
  readonly code: string;
  readonly path: string;
  readonly message: string;
}

export interface SearchResultBase {
  readonly kind: "result";
  readonly reason: StopReason;
  readonly metadata: RunMetadata;
  readonly annealing: AnnealingStats;
  readonly branchAndBound: BranchStats;
  readonly measurements: RunMeasurements;
}

export type SolveResult = SearchResultBase & (
  | { readonly status: "feasible";
      readonly incumbent: FeasibleIncumbent;
      readonly certificate: CertificateSummary }
  | { readonly status: "no-feasible-found";
      readonly incumbent: null;
      readonly certificate: CertificateSummary }
  | { readonly status: "infeasible-proven";
      readonly incumbent: null;
      readonly certificate: CertificateSummary }
);

export type SolveOutcome = SolveResult |
  { readonly kind: "error"; readonly schemaVersion: 1;
    readonly error: { readonly code:
      "INPUT_INVALID" | "UNSUPPORTED_VERSION" | "UNSUPPORTED_CONSTRAINT" |
      "INVARIANT_FAILED" | "IO_ERROR" | "INTERNAL_ERROR";
      readonly issues: readonly ValidationIssue[] } };
```

Cross-field invariants (schema plus runtime checks):
- A feasible result has independently checked membership/constraints and an interval enclosing that partition's BCC. certificate.lower equals the retained certified incumbent lower endpoint; if certificate.upper exists it is the global upper endpoint and is >= lower and >= the incumbent's true score (it may be tighter than the incumbent's own loose upper enclosure if independently justified). The aggregation policy of section 12 normally includes incumbent.upper. A pure SA run can have lower but no global upper; its gap is unavailable, proof="none", targetMet=false.
- For bounded feasible results, absolute=U-L. For L!=0 relativePercent=100*(U-L)/abs(L), exactly represented or conservatively enclosed as an upper endpoint. When U=L=0, both gaps are exactly zero. When L=0<U, kind="undefined-relative" and report the absolute gap, never a fabricated zero or JSON Infinity. Match comparison in section 2.3; use exact endpoints to check strict target thresholds (parse threshold's canonical decimal into a rational). For no incumbent, lower=null, gap unavailable; upper may be a valid global ceiling. For proven infeasible, incumbent/lower/upper=null, gap unavailable and proof="infeasible-proven", targetMet=false.
- proof="optimal-exact-gap" iff a feasible certified equality L=U supports it; proof="optimal-partition" is reserved for a separately sound dominance/exhaustion proof with remaining numeric enclosure. proof="gap-bounded" means a valid global interval exists, not that the requested threshold was met. A feasible result with reason GAP_TARGET_MET requires strict certified target satisfaction; OPTIMAL_PARTITION_WITH_ENCLOSURE may have targetMet=false. Exhaustion with unresolved numeric ambiguity must not be called optimum. Do not encode an error as a successful result or provide a newly unverified certificate after an invariant failure.
- Hashes use lowercase 64-character SHA-256 hex or null where the corresponding stage never ran. Counters are actual safe integers, including skipped stages (zero work). Unused measurements are null or empty maps; do not invent peaks, metadata or timing. Build ID is the actual commit/build fingerprint available at build/run time; record "unknown" if unavailable, and reject unknown build/runtime identity for reproducibility evidence. Deterministic comparison excludes measurements and wall-clock timestamp; same request, build, numeric/backend configuration, pinned runtime and work budget must reproduce deterministic fields and trace hashes. Time-limit runs are separately classified.
- CertificateSummary is a report of the solver-maintained mathematical bound and proof status. Independently verifying membership, incumbent score and arithmetic is possible through the public API; validating global U requires trusted bound derivations and search coverage (or a separate complete proof log/replay). A signed-looking JSON, hash or verifier returning valid does not independently prove global optimality. Export full proof traces only as explicitly versioned future functionality; current trace hashes are regression evidence, not stand-alone proof objects.

### 13.5 Public functions and internal interfaces

Expose only the stable API through src/index.ts, with declaration generation. Accept unknown at external entry points to force runtime validation, even when callers have TypeScript types. Public calls are synchronous and CPU-bound. Worker-based integration is recommended for UI/server consumers and required for CLI cooperative cancellation. No background services, singleton state or async network dependency. Public progress callbacks receive copies, not mutable core state; callbacks must not drive search ordering, and callback errors become explicit failures.

```ts
export interface ProgressSnapshot {
  readonly phase: "prepare" | "annealing" | "branch-and-bound" | "done";
  readonly annealingAttempts: number;
  readonly nodeChecks: number;
  readonly lower: RationalJSON | null;
  readonly upper: RationalJSON | null;
  readonly gap: Gap;
}

export interface RunOptions {
  readonly shouldCancel?: () => boolean; // checked at safe work boundaries
  readonly onProgress?: (value: ProgressSnapshot) => void;
  readonly wallTimeLimitMs?: number; // optional operational guard, none by default
}

export type ValidationResult<T> =
  | { readonly ok: true; readonly value: T }
  | { readonly ok: false; readonly issues: readonly ValidationIssue[] };

export interface ScoreRequest {
  readonly schemaVersion: 1;
  readonly objectiveVersion: "bcc-v1";
  readonly people: readonly PersonInput[];
  readonly capacities: readonly number[];
  readonly teamMode: TeamMode;
  readonly constraints?: ConstraintsInput;
  readonly partition: SlotPartition;
}

export interface IncumbentCheck {
  readonly status: "verified" | "invalid" | "inconclusive";
  readonly feasible: boolean;
  readonly independentOrdinaryScore: ComponentScore | null;
  readonly independentScoreInterval: ScoreInterval | null;
  readonly issues: readonly ValidationIssue[];
}

export declare function validateRequest(input: unknown):
  ValidationResult<SolveRequest>;

export declare function solve(input: unknown, options?: RunOptions):
  SolveOutcome;

export declare function scorePartition(input: unknown):
  ValidationResult<FeasibleIncumbent>;

export declare function verifyIncumbent(
  input: unknown, candidate: unknown
): IncumbentCheck;
```

scorePartition validates a ScoreRequest and scores the proposed feasible partition without any search. verifyIncumbent accepts a SolveRequest or ScoreRequest context and an untrusted candidate; it independently canonicalizes, validates and scores the partition, checks reported ordinary score and claimed incumbent enclosure against the documented numeric contract, reports discrepancies or inconclusive numeric checks explicitly (status="inconclusive" is not a verification pass), and does **not** assert that a global search bound is valid. Use the independent test oracle for algorithm verification in tiny instances, not the public scoring API as its expected-value generator.

Internal interfaces (illustrative names; keep these private so optimized layout can change):

```ts
interface Rational { readonly n: bigint; readonly d: bigint }
interface Interval { readonly lo: Rational; readonly hi: Rational }

interface PreparedProblem {
  readonly ids: readonly PersonId[];  // sorted, dense index 0..N-1
  readonly capacities: readonly number[];
  readonly teamMode: TeamMode;
  readonly responses: Int8Array;      // N*64, row-major
  readonly qNumerators: Uint8Array;   // N*8, range 0..32, denominator 32
  readonly ordinaryPairs: Float64Array; // N*N, normalized cosine; diagonal 0 for sums
  readonly pairBounds: readonly Interval[]; // logical N*N interface
  readonly constraints: CompiledConstraints;
}

type CompiledConstraints = unknown; // opaque module-private compiled structure

interface MutablePartition {
  readonly personAtSlot: Int32Array; // dense person indices, contiguous teams
  readonly slotOfPerson: Int32Array;
  readonly teamOfPerson: Int32Array;
  readonly offsets: Int32Array;
}

interface TeamStats {
  readonly pairSum: number;
  readonly loadNumerators: Uint32Array; // 8 exact sums
  readonly histograms: Uint16Array; // 8*33 counts; N<=500
  readonly maxima: Uint8Array;     // q numerator indices
  readonly score: number;
}

interface SwapPreview {
  readonly revision: number;        // partition/stats epoch
  readonly firstSlot: number;
  readonly secondSlot: number;
  readonly delta: number;
  // actual implementation also stores staged affected-team changes
}

interface IncrementalState {
  preview(firstSlot: number, secondSlot: number):
    SwapPreview | null; // null if invalid/infeasible
  commit(preview: SwapPreview): void;
  verifyAndRebase(): void;
  snapshot(): SlotPartition;
}

interface BoundResult {
  readonly compatibilityUpper: Rational;
  readonly coverageUpper: Rational;
  readonly redundancyLower: Rational;
  readonly upper: Rational; // safe aggregate, parent-capped
  readonly pass: "cheap" | "strong";
}

interface SearchNode {
  readonly path: readonly SlotId[]; // replay using deterministic person selection
  readonly depth: number;
  readonly creationSequence: number;
  readonly bound: Rational;
  readonly strengthened: boolean;
  // immutable or reconstructible assignments and partial statistics
}
```

CompiledConstraints is an opaque placeholder for an actual typed private interface, not permission to use any/unsafe casts. Dense indices never escape public membership output. Logical pairBounds may be implemented with packed/shared rational endpoint storage rather than allocating N*N objects; include an accessor with explicit ownership. Diagonal sentinel is only for self-excluded sums, not mathematical cosine of a vector with itself. Typed arrays are mutable despite readonly properties; encapsulate them, do not hand writable backing buffers to consumers. Previews are single-use, revision-bound and must not be externally forgeable; stale, foreign or double-committed preview is an invariant error. Rejected preview is dropped without mutation. Rebase increments the revision. Store integer histogram counts and loads exactly, ordinary pair sums as float64; keep certificate arithmetic separate.

Implement independent constraint checks, cheap/strong bounds and incumbent certification as explicit functions over a prepared problem and the appropriate immutable snapshot. Use a comparator that compares Rational by exact cross multiplication rather than Number conversion to order U. Add a single frontier ownership API for register/retire so it is impossible to discard an active parent on interruption. Budget tokens have explicit reserve/complete semantics; do not hide RNG or branch work in incidental getters. No cache/ranking value of type number may be assigned to a certified Rational without a proven enclosure conversion.

### 13.6 CLI, schemas and offline workflow

Expose a thin CLI (not a web server). Proposed commands after compiling:

```sh
cd solver
npm ci --offline                  # requires previously provisioned dependency cache
npm run build
node dist/src/cli/main.js solve --input request.json --output result.json
node dist/src/cli/main.js solve --input - --output - --time-limit-ms 300000
node dist/src/cli/main.js score --input score-request.json --output -
node dist/src/cli/main.js verify --input verification-request.json --output -
npm test
npm run test:exhaustive
npm run test:repro
npm run bench -- --size 24 --mode hybrid
```

Use npm ci without offline flag only for initial explicitly permitted provisioning; do not assume the desktop has internet/cache. If provisioning is unavailable, report the missing dev toolchain rather than silently changing runtime or package versions. The build scripts invoke the pinned local compiler; tests compile separately, and scripts/run-tests.mjs uses node built-ins to deterministically discover selected compiled test files and invoke node --test. No runtime package installation or network on solve/score/verify.

For solve, request JSON is the contract in 13.3; '-' means stdin or stdout. --time-limit-ms is the only operational timing override in v1 (positive safe integer), recorded in metadata; no parameter overrides hidden in environment variables. score uses ScoreRequest; verify uses {context: SolveRequest|ScoreRequest, candidate: FeasibleIncumbent}, and returns the IncumbentCheck result, not a proof of global optimality. No input rewriting or overwrite of an existing output file without an explicit --overwrite flag; reject input/output collision. Write output files atomically via same-directory temporary file then rename. Standard output contains exactly one machine-readable JSON result with trailing newline when output is '-'; progress/diagnostics go to stderr, no debug logs interleaved with JSON. Errors use the versioned error envelope for solve, with documented structured validation errors for score/verify and CLI I/O failures. CLI parent runs CPU-bound solve in a Node worker, handles SIGINT, sets a shared atomic cancellation flag, and waits for the worker's cooperative safe checkpoint and final result. A forced kill or crash can lose the result; do not promise a recoverable certificate without an actual safe checkpoint. No synchronous-main-thread AbortSignal promise; direct API shouldCancel must be safe/pollable, and a time guard uses an injected monotonic clock only for stopping.

Exit codes: 0 for a valid result satisfying the command contract (including a feasible budget-limited solve or proven infeasibility; inspect status/reason/targetMet, not exit code alone); 2 for invalid input/unsupported schema/constraints/arguments or a failed or inconclusive incumbent verification; 3 for I/O/internal/invariant error; 4 for a valid no-feasible-found result; 130 for SIGINT cancellation with partial/no incumbent (preserve safely returned result). An unmet benchmark target is reflected in the benchmark report and a nonzero benchmark gate exit (proposed 5), not a generic solver error. Distinguish cancelled for budget/operational reasons from proven infeasibility.

Commit JSON Schema draft 2020-12 for request and outcome, including additionalProperties:false, literal version values, length/enum constraints, rational string patterns, nullable bounds, and discriminated union shapes. Schemas are documentation and interoperable validation artifacts; TypeScript runtime validation performs cross-field and mathematical constraints that schemas cannot express (e.g. capacities sum, nonzero norm, role/ID references, bounds/gap invariants). Maintain score/verify contract definitions in the schemas or separate schemas when implemented. Test schema examples with the runtime parser and serializer; no external JSON Schema validation engine at runtime. A failed validation must not trigger any optimization.

### 13.7 Example contract and implementation gates

Construct the four-person golden request from section 11 without real personal data (the JSON produced by serializing this object is the CLI input; each response vector has exactly 64 entries):

```ts
const positive = Array<Response>(64).fill(2);
const negative = Array<Response>(64).fill(-2);
const example: SolveRequest = {
  schemaVersion: 1, objectiveVersion: "bcc-v1", searchVersion: "hybrid-v1",
  people: [
    { id: 0, responses: positive }, { id: 1, responses: positive },
    { id: 2, responses: negative }, { id: 3, responses: negative }
  ],
  capacities: [2, 2], teamMode: "unlabeled",
  search: {
    mode: "hybrid", seed: 20270101, boundPolicy: "ladder",
    budgets: { annealingAttempts: 100, nodeChecks: 100,
               expansions: 100, strongPasses: 100, liveRecords: 100 },
    target: { kind: "exact" }
  }
};
```

Expected mathematical core for that fixture if search certifies the optimum (illustrative fields only, not an actual run or the entire response; real output includes metadata, statistics and measurements):

```json
{
  "kind": "result",
  "status": "feasible",
  "reason": "OPTIMAL_CERTIFIED",
  "incumbent": {
    "partition": {"mode":"unlabeled","teams":[[0,1],[2,3]]},
    "ordinaryScore":{"compatibility":2,"coverage":1,"redundancy":1,"total":1.1},
    "certifiedScore":{
      "lower":{"numerator":"11","denominator":"10"},
      "upper":{"numerator":"11","denominator":"10"}
    }
  },
  "certificate": {
    "lower":{"numerator":"11","denominator":"10"},
    "upper":{"numerator":"11","denominator":"10"},
    "gap":{"kind":"finite",
           "absolute":{"numerator":"0","denominator":"1"},
           "relativePercent":{"numerator":"0","denominator":"1"}},
    "proof":"optimal-exact-gap",
    "targetMet":true
  }
}
```

The ordinary floating-point total is illustrative and may differ by rounding; rational expectations are exact. Preserve canonical ordering, declared versions and all counters. Contract tests must cover valid fixture and invalid variants, both team modes, optional constraints, invalid initial partition, seed/range validation, zero proposal/node budgets, exact/undefined/unavailable gap, proven infeasibility, no-feasible-found, cancellation, unknown version/fields, canonical JSON roundtrip and stable hashes under input person reordering. Exercise CLI stdin/stdout, output collision protection, structured failures and fresh-process reproducibility. Test that typed-array mutation or stale preview cannot corrupt immutable prepared input or another run. The independent oracle tests must inspect all exposed feasibility, objective and certificate invariants without importing their production implementations.

Add package build/typecheck/test scripts and an API declaration test early in Session 1. Implement the schemas and fixtures alongside the API; revise explicitly if code evidence demands it. Keep README concise with API examples, benchmark profiles and results linked to this roadmap. Document the actual license consistently with the repository; do not introduce or remove third-party rights notices. No source implementation, package installation, publication to npm, test execution or application integration is implied by this specification.

**Status:** module boundaries, file structure, public/internal interfaces, input validation, output certificate format, CLI and contract tests specified; implementation and verification are pending.

## 14. Detailed six-session implementation plan (reference v1)

This is the execution backlog, not a record of completed code. The earlier design sections and Session 1–6 overview remain the authoritative objective, numeric, search and API contracts. The six sessions below have stable task IDs and explicit dependencies/gates; close a task only after its implementation, tests and review evidence are committed. No date or duration guarantee is implied. Track each session as a GitHub issue/project item (the detailed checklists below are the task breakdown); preserve IDs if moving items or adding follow-ups. Start every issue as Todo. Do not submit the evaluation or implement unrelated app changes in these planning tasks.

### 14.1 Dependency graph and execution rules

```text
S1 -> S2 -> S3 --\
 |                 +--> S5 -> S6
 +--> S4 ---------/
       ^
       S2 oracle (verification dependency)
```

Run the six agreed sessions in order for the evaluation workflow, even where independent implementation could proceed earlier. S4 can be designed after S1 but needs the S2 oracle before closure; S5 is blocked by S2/S3/S4. S6 is blocked by S5 evidence. The critical gates are numeric validity, independent oracle agreement, admissibility and safe frontier coverage, differential/reproducibility correctness, then performance evidence. If an earlier gate fails, unblock it before progressing. Correctness is mandatory; the three gap objectives are empirical engineering targets, not excuses to falsify certificates.

### 14.2 Session 1 — Foundation: objective, numeric core and data contract

**Dependencies:** None; sections 2 and 13 are the frozen design inputs.

| ID | Task | Implementation / evidence |
| --- | --- | --- |
| S1.1 | Bootstrap standalone package | Pin available Node/TypeScript/@types/node versions; create solver/package.json, lockfile, strict ESM tsconfig, .node-version, .gitignore, build/typecheck/test scripts and minimal exports. Verify offline build after dependency provisioning; keep root Angular/Supabase unchanged. |
| S1.2 | Implement domain and validation | Create versioned request/response types, constants, canonical partition and structured validation. Validate 64 responses, unique IDs, capacities, seeds, role/constraint references, malformed vs infeasible cases; normalize canonical fixture/request hash inputs. |
| S1.3 | Implement conservative numeric primitives | Implement BigInt rational reduction/comparison, integer square root and sign-aware interval endpoints for normalized cosine. Test exact square roots, negative dot products, precision refinement, zero and boundary cases. |
| S1.4 | Implement raw features and full scoring | Build dense index, q numerators, ordinary pair and conservative pair accessors; implement ordinary full score plus independent-from-cache certified scoring and feasibility checks. Add exact golden examples and edge cases. |
| S1.5 | Define schema/API skeleton and fixtures | Add request/outcome schemas, scorePartition and verifyIncumbent stubs or functional score-only entry points with explicit unsupported-search status; commit synthetic goldens and reproducible fixture generator with literal checks. Never emit fabricated solve outcomes. |

**Deliverables:** Buildable standalone TypeScript package, validated request/partition, synthetic fixtures, ordinary and conservative scoring, unit/contract test report.

**Acceptance gates:**
- [ ] Typecheck/build and fast tests succeed on recorded runtime with no runtime dependencies or database/network.
- [ ] Four-person golden partition scores 11/10 vs 3/5 exactly; identical vectors tie as in §11; all malformed cases reject, and every certified score encloses independent expected truth.
- [ ] Numerical primitive tests cover zero/negative/irrational and rational cases; deterministic canonicalization and hashes pass; application files remain unmodified.

### 14.3 Session 2 — Independent oracle and exact branch-and-bound

**Dependencies:** S1 complete: domain, validated features, numeric contract, full scoring.

| ID | Task | Implementation / evidence |
| --- | --- | --- |
| S2.1 | Implement test-only exhaustive oracle | Enumerate unlabeled partitions via smallest-ID anchor and labeled slots separately; independently validate/score from raw responses, exact rational/enclosure truth and leaf counts. No production score, cache, bound or pruning imports. |
| S2.2 | Implement constraints and branching | Compile supported pair/slot/role constraints; implement partial checks, scarcity/MRV, safe empty-slot symmetry, stable child ordering and canonical partition. When a constraint is unsupported return explicit error. |
| S2.3 | Implement cheap admissible bound | Implement C0/V0/R0, equal-size R1 and parent ceiling using conservative arithmetic; test complete nodes and component inequalities against oracle completions. |
| S2.4 | Implement frontier, budgets, incumbent and exact search | Stable best-bound heap, immutable/reconstructible state, certified incumbent updates, checked tokens, active-parent registration, terminal scoring and global L/U. Provide B&B-only mode with no SA; handle no incumbent, zero budgets, proven infeasibility and interrupted expansions. |
| S2.5 | Test search coverage and pruning | Compare no-prune branch leaves to oracle counts/keys, independently audit every selected pruned node, test tied optima, unequal capacities, constraints and deterministic budget prefixes; refine or report numerical ambiguity explicitly. |

**Deliverables:** Standalone exact/budgeted B&B baseline, independent exhaustive oracle, conservative certificates and reproducible tiny-instance test evidence.

**Acceptance gates:**
- [ ] Oracle counts 3, 15, 35, 1,575 and 5,775 on specified N=4/6/8/10/12 cases; exact rational optimum agreement, no unsupported optimality claims on ambiguous intervals.
- [ ] All designated cheap-bound partial-node and pruning audits pass; independently checked feasibility and L<=OPT<=U at each forced interruption.
- [ ] Symmetry/non-symmetry runs agree on objective and feasible coverage; budget/memory accounting and error/infeasibility distinctions pass.

### 14.4 Session 3 — Advanced admissible bounds and certified arithmetic

**Dependencies:** S2 complete: baseline search, oracle, bound/certificate primitives.

| ID | Task | Implementation / evidence |
| --- | --- | --- |
| S3.1 | Implement compatibility C1/C2 | Top-k pair and degree-capacity upper bounds with correct final-size denominators, stable ordering and outward-safe arithmetic; retain valid C0 minimum. |
| S3.2 | Implement coverage V1/V2 | Residual-slot and global distinct-winner upper bounds with correct capped maxima and candidate accounting. |
| S3.3 | Implement redundancy R0/R1/R2 | Sorted feasible load intervals, Jensen only for equal sizes, box-constrained convex water-filling dual and deterministic rational bracket/bisection; use downward-safe dual rather than primal estimate. |
| S3.4 | Integrate bound ladder and refinement | Cheap/strong reservations, stable reinsertion, parent caps, early domination, 24 bisection steps, precision policy and interruption-safe state. Instrument each bound and maintain valid U for partial work. |
| S3.5 | Run bound audits and ablation | Check every designated tiny-node completion against individual and combined bounds; test dominance where proven, numeric edge cases and constrained relaxed candidate sets. Compare root/node bounds and pruning against cheap-only baseline on same fixtures. |

**Deliverables:** C0–C2, V0–V2, R0–R2 ladder, proof-linked implementation, exhaustive admissibility and cheap/strong comparison report.

**Acceptance gates:**
- [ ] No admissibility or unsound pruning counterexample on the section 11 suite; inconclusive mandatory checks are diagnosed, not counted as pass.
- [ ] Dual evaluations are safe lower bounds on penalties, and combined node U is never above parent cap. Search results remain oracle-consistent.
- [ ] Report measured bound strength/time/work and regressions; stronger bounds need not meet benchmarks yet, but any unproved or harmful optimization is disabled/versioned.

### 14.5 Session 4 — Incremental scoring and seeded simulated annealing

**Dependencies:** S1 complete for implementation; S2 oracle needed for differential checks. S3 may be separate development work but must close before S5.

| ID | Task | Implementation / evidence |
| --- | --- | --- |
| S4.1 | Implement local sufficient statistics | Build pair sums, exact dimension loads/histograms/maxima, reverse mapping and full recompute state; implement versioned swap preview and pair/load/coverage deltas touching only two teams. |
| S4.2 | Enforce transactional moves and rebase | Reject invalid/rejected/stale/foreign swaps without state mutation; verify rollback/inverse swap, unaffected teams and periodic full rebase at 1,024 attempts; abort on divergence. |
| S4.3 | Implement deterministic PRNG and initialization | Xorshift32 literal test vectors, unbiased randBelow, seeded Fisher-Yates, valid initial partition and cross-team index mapping; enforce exact draw order and one-team handling. |
| S4.4 | Implement annealing loop and candidate retention | Metropolis log test, geometric cooling, budget-based stop and stable ties; independently rescore and certify candidates, no annealing-only global upper bound; retain best separately from current. |
| S4.5 | Run differential/reproducibility suites | All cross-team swaps on tiny golden partitions, 10,000-attempt random sequences with fixed seeds, large diagnostic traces, scripted acceptance edge cases and two fresh-process runs; measure score/recompute cost. |

**Deliverables:** Incremental scorer, seeded SA-only mode, independently certified incumbent, replayable differential and reproducibility evidence.

**Acceptance gates:**
- [ ] Every checked incremental statistic/delta matches raw full recomputation under specified tolerances; integer state and rejection invariants match exactly.
- [ ] PRNG seed 1 matches five golden outputs; exact trace/counters/canonical result reproduce under pinned runtime; invalid inputs and one-team cases behave explicitly.
- [ ] SA best is verified feasible, never claims a bound/gap from convergence, and reference work budgets remain unchanged.

### 14.6 Session 5 — Hybrid orchestration, CLI and benchmark harness

**Dependencies:** S2, S3 and S4 complete; S1 public contract stable.

| ID | Task | Implementation / evidence |
| --- | --- | --- |
| S5.1 | Integrate hybrid pipeline | Prepare once; SA warm start and certified L; cheap/strong best-bound frontier, deterministic targets/stops and safe interruption (including no incumbent). Reuse single incumbent store; do not prune from heuristic scores. |
| S5.2 | Complete stable API, reporting and schemas | Implement solve/score/verify, strict normalization, rational JSON, gap/status invariants, metadata, deterministic hashes/traces, budget counters and cancellation hooks. Build declaration exports and contract tests. |
| S5.3 | Complete CLI and worker execution | Implement stdin/files, strict JSON, stdout/stderr isolation, collision/atomic write checks, exit codes, worker-based cooperative cancellation; no host application changes or required network. |
| S5.4 | Freeze reproducible benchmark profiles | Commit hashed synthetic 24/100/500 fixtures with seeds and caps; freeze §12 logical work budgets and comparison modes (SA-only, B&B-only, hybrid, cheap-only). Record runtime/build/toolchain/version; disable wall-time guard for deterministic runs. |
| S5.5 | Run first comparative benchmark pass and profile | Collect feasible partition, independent L/U, gap, termination reason, counters, root/phase bounds, elapsed time and measured peak memory. Profile scoring/bounds; only introduce separately versioned safe changes after tests. |

**Deliverables:** Integrated standalone solver API and CLI, frozen fixture manifest, first machine-readable benchmark/comparison report and profiling evidence.

**Acceptance gates:**
- [ ] Hybrid/cheap-only/SA-only modes return valid contract outputs; premature stop preserves active parent and U; full certificate arithmetic and CLI tests pass.
- [ ] All three reference profiles run to logical stop or documented interruption/error; report actual certified gap or unavailable, never substitute target.
- [ ] Tested output/fixture/hash reproducibility on selected cases; no network/database dependency and no Angular/Supabase modifications.

### 14.7 Session 6 — Release verification, evidence and documentation

**Dependencies:** S5 complete with frozen profiles; all S1–S4 correctness gates closed.

| ID | Task | Implementation / evidence |
| --- | --- | --- |
| S6.1 | Run complete correctness suite | Run typecheck, build, fast, exhaustive, differential, contract, mutation and interruption suites; fix regressions and add replayable fixtures; record pass/fail/inconclusive counts and build identity. |
| S6.2 | Run reference reproducibility suite | Run two fresh processes per N=24/100/500 with same fixture/config/seed/runtime, no wall-time guards; compare deterministic partition, L/U, gap, reason, stats and trace hashes. |
| S6.3 | Audit certificates and benchmark outcomes | Independently verify candidate membership/score and gap arithmetic; inspect search coverage and numerical ambiguity. Compare 0% / <5% / <10% against actuals; distinguish proof of optimum from residual numeric enclosure. |
| S6.4 | Publish developer and user documentation | Document standalone setup, API/CLI examples, objective and proofs, supported constraints, status definitions, reproducibility, performance and known limitations; link solver README to root roadmap. Keep licenses/rights notices and synthetic-only fixtures. |
| S6.5 | Package release evidence and unresolved tasks | Publish commit/version/hash manifest, commands, full machine-readable test/benchmark artifacts and concise results; record missed targets as open performance follow-ups, not as success. Review clean source-only repo, no secrets, node_modules or generated build artifacts. |

**Deliverables:** Verified versioned solver release candidate, developer documentation, reproducible test/benchmark evidence, and explicit outstanding performance/precision limitations.

**Acceptance gates:**
- [ ] No known correctness defect, no failed/inconclusive mandatory correctness tests, and all deterministic reference comparisons match; otherwise release blocked.
- [ ] Benchmark targets are evaluated independently: 24 literal certified 0%, 100 strictly <5%, 500 strictly <10%; if missed, publish actual and keep target task open. A valid but slower/looser solver may be labeled experimental, never target-complete.
- [ ] Evidence includes build identity, hashes, commands, statuses and real limitations. Application unchanged; source/license hygiene review passes.

### 14.8 Work tracking and handoff protocol

- Each session issue carries the five stable implementation task IDs, its dependencies, deliverables and acceptance checklist. Use Todo -> In progress -> Done (or equivalent project status), with blocked work noted in the issue; closing an issue requires attached evidence, not just a completed checklist. Keep partial implementation distinct from completed design in §4. No individual assignee, due date or estimate is presumed. Open follow-up issues for defects, performance gaps, or changed design rather than silently weakening an acceptance gate.
- At the beginning of a session, identify the prior commit and completed gates; read the relevant roadmap sections; give detailed implementation asks and rationale; integrate and review incremental changes, run tests, and correct defects before proceeding. Keep each task in a reviewable commit/PR where practical, and link it to its issue. Do not claim an implemented feature before actual execution.
- Session evidence: commit/build ID, changed file paths, command lines, pinned runtime, fixture hashes, expected vs actual results, test counts and first failed/inconclusive example, performance observations when applicable, and remaining limitations. Record explicit human review notes and verify source-only cleanliness. Run prior fast gates after each change and the relevant exhaustive suites before closure; no testing by the solver alone in place of independent oracle validation.
- Distinguish **correctness gate**, **performance target met**, and **release candidate**. A valid interrupted certificate or an honestly missed performance target can be documented, but a missed target does not become achieved. No benchmark numbers in the roadmap until measured. No production development, deployment, app changes or evaluation submission is authorized by this planning section alone.
