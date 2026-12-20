# 16 · Matched reference implementation

Dependencies and status live in [the register](../SLICES.md#delivery-register).

## Objective

- Measure the incremental contribution of the stack against an agency-relevant alternative.

## Implementation

- Pre-register a reference stack with a reviewer. Use the same schemas, fixtures, security controls, crash assumptions, hardware budget and API outcomes.
- Separate the shared PostgreSQL controls from BEAM recovery and Phoenix rendering. Include a native-helper-off comparison and a simple Elixir reference function.
- Provide equivalent time for engineering and tuning, alternate trial order and document all deviations.

## Acceptance

- Run the same correctness tests and at least five paired trials per workload. Report uncertainty, operating costs, development effort, memory, maintainability notes and results unfavorable to either solution.
- Explain any asymmetrical capabilities and withhold conclusions for unmatched scenarios.

## Stop

- Unfair reference, unreported errors, irreproducible workloads or an unexplained correctness difference. Mark the comparison inconclusive.

## Evidence

- Versioned side-by-side report including raw data, reproducible commands, confidence intervals and limitations.
