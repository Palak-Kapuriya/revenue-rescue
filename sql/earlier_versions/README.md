# Earlier versions

The first version of the pipeline, kept to show how it changed. The current version is in `sql/01` to `sql/05`.

| File | What changed later |
| --- | --- |
| `01_abandoned_high_intent.sql` | Picked the top 3 shoppers per minute. Now it's 15, with intent tiers and browse styles (`03_shoppers.sql`). |
| `03_agent_v2.sql` | Discount caps by rank (1 to 3). Now they're by tier and browse style, with free shipping and reminders as options. |
| `04_recovery_actions_v2.sql` | Parsed 6 output fields. Now it's 8 (adds incentive and send-within). |
| `05_rescue_kpis.sql` | Per-minute KPIs. Replaced by the owner briefing agent (`05_owner_briefings.sql`). |
| `06_lightning_queries.sql` | Example Lightning Tables queries. |

`demo/index.html` replays decisions from this version.
