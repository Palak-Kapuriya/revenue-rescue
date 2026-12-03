# revenue-rescue

Real-time win-back for online shoppers who browse a lot but leave without buying. Built on Confluent Cloud (Flink SQL, Streaming Agents, Lightning Tables) for the Streamhouse AI Day APAC hackathon, Dec 2026.

## Why

I'm a software engineer at a retail company that runs several ecommerce sites, and abandoned sessions are one of the biggest silent revenue leaks we see. Most stores only find out in the next day's report, and then send the same discount email to everyone hours later. By then the shopper has bought somewhere else, and the blanket discount gives away margin on people who would have come back anyway. With multiple sites the problem multiplies: the same shopper can browse one store, leave, and nobody acts on it in time.

The idea here is to catch the high-intent ones while they're still warm, and only spend discount where it actually matters.

## How it works

Every minute:

1. Flink groups clicks and orders into 1-minute windows, joins them (LEFT window join) and keeps the 3 shoppers who spent the most time on site without placing an order (window Top-N).
2. A second Flink job sums revenue every 20 seconds and runs `ML_DETECT_ANOMALIES` on it, so we always have live revenue, a forecast, and a NORMAL / REVENUE DROP / REVENUE SPIKE flag.
3. Each shopper gets joined with that live store context and sent to a streaming agent (Claude Sonnet 4.6, hosted on Confluent, no API key needed).
4. The agent picks an action (email offer, SMS nudge, retargeting ad or nothing), a discount, a priority and the message, and explains why.
5. A last job turns the decisions into per-minute KPIs (revenue at risk, expected recovered revenue). I do the money maths in Flink rather than trusting the model with it.
6. Lightning Tables on the output topics, so an email/SMS/ads system can query decisions in milliseconds.

```mermaid
flowchart LR
  C[clicks] --> A[1-min windows + window join + top 3]
  O[orders] --> A
  O --> B[20s revenue + ML_DETECT_ANOMALIES]
  A --> T1[(abandoned_high_intent)]
  B --> T2[(revenue_health)]
  T1 --> J[join live context]
  T2 --> J
  J --> G[revenue_rescue_agent_v2]
  G --> T3[(recovery_actions_v2)]
  T3 --> L[Lightning Tables]
  T3 --> K[(rescue_kpis)]
```

### Discount rules given to the agent

- Rank 1 shopper: up to 15% off. Rank 2: up to 10%. Rank 3: up to 5%.
- Revenue below forecast, or a REVENUE DROP: be more aggressive (up to +5 points, never over 20%).
- Revenue above forecast, or a REVENUE SPIKE: protect margin, small or no discount, SMS over email.
- If a reminder is enough, don't discount.

Example from the live run (16:59): a rank 2 shopper with 512s on site, revenue at $55,486 vs a forecast of $53,813. The agent went with an SMS nudge at 7% because the store was already above forecast.

## Results from the live run

29 decisions between 16:51 and 17:00 AEDT on 3 Dec:

- 21 win-back actions sent, 8 shoppers left alone
- $1,600.60 revenue at risk (live average order value per shopper)
- $406.76 expected recovered revenue, roughly a quarter of what was at risk
- average discount 7.9%, and the agent stayed within the caps every time
- decision lands within a minute of the shopper's session window closing

Expected recovered = average order value × agent's estimated conversion × (1 − discount). The conversion numbers are the agent's estimates, so the next step would be an A/B test against a control group to measure the real uplift.

## Files

- `sql/01_abandoned_high_intent.sql` – windows, window join, top 3 non-buyers per minute
- `sql/02_revenue_health.sql` – 20s revenue + anomaly detection
- `sql/03_model_and_agent.sql` – `CREATE MODEL` (Confluent-hosted Claude) and `CREATE AGENT`
- `sql/04_recovery_actions_v2.sql` – context join + `AI_RUN_AGENT` + parsing the reply into columns
- `sql/05_rescue_kpis.sql` – per-minute impact numbers
- `sql/06_lightning_queries.sql` – example Lightning Table queries
- `demo/index.html` – animated pipeline view that replays the decisions captured from the live run

## Running it

Everything runs in the Confluent Cloud SQL workspace, nothing local.

1. Environment + Standard cluster on AWS + a Flink compute pool in the same region.
2. Run the `sql/` files in order (catalog = your environment, database = your cluster). The INSERT / CTAS statements keep running as streaming jobs.
3. Turn on Lightning Tables for `recovery_actions_v2` and `revenue_health`.
4. `SELECT * FROM recovery_actions_v2;` and `SELECT * FROM rescue_kpis;`

Data comes from Confluent's built-in `examples.marketplace` streams, so it works on a fresh account.

### Gotchas I hit

- A plain `CREATE TABLE ... AS` with the Top-N query failed with "Key columns must appear at the beginning of the table schema", so `abandoned_high_intent` is created first and filled with `INSERT INTO`.
- `system.anthropic.*` models can be called directly in `AI_COMPLETE`, but an agent needs a registered model, hence `CREATE MODEL ... 'provider' = 'confluent'`.
- The KPI job reads from a CTE because `recovery_actions_v2` already has a `window_end` column, which clashes with the TUMBLE output.

## Schemas

Sources (`examples.marketplace`):

- `clicks(click_id STRING, user_id INT, url STRING, user_agent STRING, view_time INT)`
- `orders(order_id STRING, customer_id INT, product_id STRING, price DOUBLE)`

Outputs:

- `abandoned_high_intent(window_start, window_end, customer_id INT, intent_rank BIGINT, clicks BIGINT, total_view_sec INT)`
- `revenue_health(window_start, window_end, orders BIGINT, revenue DOUBLE, avg_order_value DOUBLE, expected_revenue DOUBLE, revenue_status STRING)`
- `recovery_actions_v2(window_end, customer_id, intent_rank, clicks, total_view_sec, revenue_status, live_aov, live_revenue_20s, forecast_revenue_20s, action, discount_pct, priority, message, expected_conversion_pct, reasoning, raw_response)`
- `rescue_kpis(window_start, window_end, shoppers_targeted, actions_sent, revenue_at_risk, expected_recovered_revenue, avg_discount_pct, revenue_status)`
