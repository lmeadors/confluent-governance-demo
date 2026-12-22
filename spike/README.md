# Assumption tests

Throwaway code that tested the assumptions behind the restructure. The results are in step 2 of [restructure-plan.md](../restructure-plan.md). It is kept as evidence, and is **not** an example to copy.

| Directory    | Tests                                                                                        |
|--------------|----------------------------------------------------------------------------------------------|
| `governance` | subject role bindings beside a Basic cluster; creates the scoped keys that `domain` uses     |
| `domain`     | managing topics and schemas with only those scoped keys; reads `governance`'s state directly |
| `read-grant` | one domain reading another's topic and schema through a grant; `check.py` runs the checks    |

Applying `governance` or `read-grant` creates real Confluent Cloud resources. Destroy them afterwards: `domain` first, then `governance`.
