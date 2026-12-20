# Game day: <service> – <date>

Copy this file to `YYYY-MM-DD-<service>.md`, fill the plan before the day,
and the observations during it.

## 1. Scope
- **Service / namespace:**
- **Environment:** (never production for a first run)
- **Date, time window (UTC):**
- **Experiments:** (files in `gitops/chaos/<service>/`)

## 2. Roles
| Role | Who | Responsibility |
|---|---|---|
| Game master | | Runs the plan, starts/stops each experiment, calls abort |
| Observer(s) | | Watch dashboards, logs, traces; fill the observations table |
| On-call / responder | | Responds exactly as in a real incident, using the runbooks |
| Scribe | | Timeline with timestamps |

## 3. Steady state
What "healthy" looks like, as numbers, measured for 15 minutes before starting:
| Signal | Query / dashboard | Normal value |
|---|---|---|
| Availability SLI | | |
| Latency p99 | | |
| Replicas / nodes | | |

## 4. Hypotheses
One line per experiment: "When X happens, Y stays within Z because W."

## 5. Abort criteria
Stop everything immediately (`kubectl -n <ns> delete workflow,podchaos,networkchaos,stresschaos --all`) if:
- a page fires for a service **outside** the scope,
- the SLO guard in the workflow trips (automatic abort),
- the game master or the on-call says stop. Anyone can call it.

## 6. Pre-flight checklist
- [ ] Stakeholders told (channel, time window)
- [ ] Steady state recorded
- [ ] Rollback / abort command tested
- [ ] Dashboards open, alert channel visible
- [ ] Runbooks linked from the alerts that might fire

## 7. Observations
| Time (UTC) | Experiment | Expected | Observed | Alert fired? | Runbook useful? |
|---|---|---|---|---|---|
| | | | | | |

## 8. Results
| Hypothesis | Held? | Evidence (link to graph / trace) |
|---|---|---|
| | | |

## 9. Follow-up actions
| Action | Owner | Ticket | Due |
|---|---|---|---|
| | | | |

## 10. Retro (blameless)
- What went well?
- What surprised us?
- What will we change (code, alerts, runbooks, this template)?
