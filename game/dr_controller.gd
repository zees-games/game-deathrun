extends GSFpsController

## The first-person controller. What the course does around a tick is [DrPlayer]'s: it is posed before the step, and
## carries whoever stands on it from the `simulated` signal, so a predictor's replayed ticks get both.
