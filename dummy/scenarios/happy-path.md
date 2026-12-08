---
expect: handed-over
---
# Add a power method to the Calculator

`Calculator#power(base, exponent)` returns `base ** exponent`, and the chain
gets a matching `power(n)`.

Acceptance:
- `power(2, 10)` is `1024`.
- `chain(2).power(3).result` is `8`.
- Tests cover both.
