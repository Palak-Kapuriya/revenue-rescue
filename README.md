# Revenue Rescue

A real-time pipeline that spots online shoppers who browse a lot but leave without buying, and decides how to win each one back within a minute.

Built on Confluent Cloud: Flink SQL for the stream processing, Flink's built-in ML for revenue forecasting, and two Claude streaming agents for the decisions and the owner summaries. I built it in a day at Confluent's Streamhouse AI Day (Dec 2026).

**Live demo:** [revenue-rescue-demo.vercel.app](https://revenue-rescue-demo.vercel.app/). It replays real agent decisions captured from the live pipeline.

## The problem

I work on several ecommerce sites. A lot of shoppers spend ages on the site and then leave without buying, and we only find out in the next day's report. The usual fix is a generic discount email hours later. By then the shopper has moved on, and the blanket discount gives away margin on people who would have bought anyway.

So I wanted to answer two questions while the shopper is still interested:

1. Which non-buyers are worth chasing right now?
2. What's the cheapest thing that will bring each one back?

## How it works

```mermaid
flowchart LR
    C[clicks stream] --> A[Flink: top 15 high-intent<br/>non-buyers per minute]
    O[orders stream] --> A
    O --> R[Flink: revenue every 20s<br/>+ ML_DETECT_ANOMALIES]
    A --> J[Join shopper +<br/>live store context]
    R --> J
    J --> AG[Claude agent:<br/>win-back decision]
    AG --> T[(recovery_actions_v3)]
    T --> B[Claude agent:<br/>owner briefing every 2 min]
    B --> OB[(owner_briefings)]
    T --> L[Lightning Tables<br/>+ owner dashboard]
    OB --> L
```

1. **Find the shoppers.** Every minute, Flink joins clicks to orders, keeps the people who didn't buy, and ranks the top 15 by time on site. Each one gets an intent tier (HOT, WARM, COOL) and a browse style based on how they browsed (deep reader, comparison shopper, browser).
2. **Watch revenue.** Every 20 seconds, Flink sums revenue and runs `ML_DETECT_ANOMALIES` (ARIMA) to forecast it and flag a drop or a spike.
3. **Decide.** Each shopper is joined with the live revenue context and sent to a Claude agent (hosted by Confluent). It picks an action (email offer, SMS nudge, retargeting ad or nothing), an incentive and a message.
4. **Summarise.** A second agent reads the last 2 minutes of decisions and writes the owner a short briefing with one recommendation.
5. **Serve.** Results land in Kafka topics and Lightning Tables, so an email, SMS or ad tool, or the owner dashboard, can query them with SQL.

Stream lineage from the running pipeline in Confluent Cloud:

![Stream lineage](docs/stream-lineage.png)

## Design decisions

- **Hard limits on discounts.** The agent can't give away whatever it likes. Discounts are capped by tier (HOT 15%, WARM 8%, COOL 3%), with up to 5 extra points only when revenue is below forecast, and a hard max of 20%. It's told to use free shipping or a reminder before a discount.
- **Browse style changes the offer.** A deep reader is weighing up one product, so reassurance (free shipping, returns) works better than a discount. A comparison shopper is price sensitive, so a time-limited discount makes more sense.
- **Live revenue context.** When the store is already doing better than forecast, the agent protects margin. When revenue drops, it pushes harder.
- **Numbers are calculated in Flink, not by the model.** Revenue at risk and expected recovered revenue (order value × expected conversion × (1 − discount)) are calculated in SQL, so the totals in the briefings are calculated, not made up by the LLM.
- **Structured output.** The agent replies in fixed labeled lines, which Flink parses into typed columns with `REGEXP_EXTRACT` and `TRY_CAST`. A malformed reply comes through as a null in that column, so it doesn't break the job.

## Results

In a 10-minute live run on Confluent's sample marketplace streams, the agent:

- acted within a minute of each shopper leaving
- flagged about **$1,600** of revenue at risk
- estimated about **$407** in recovered revenue
- gave an average discount of **7.9%** when it offered one

The recovered revenue figure is based on the agent's own conversion estimates, not real conversions. The next step would be an A/B test against a standard abandoned-cart email.

## Tech stack

Confluent Cloud (Kafka, Flink SQL, Streaming Agents, Lightning Tables), `ML_DETECT_ANOMALIES`, Claude Sonnet 4.6 via Confluent's hosted models, Bash + Confluent CLI for deployment, and a small HTML dashboard with a Vercel serverless function.

## Repo layout

| Path | What it is |
| --- | --- |
| `sql/01_revenue_health.sql` | Revenue every 20s with anomaly detection and forecast |
| `sql/02_model.sql` | The Confluent-hosted Claude model |
| `sql/03_shoppers.sql` | Top 15 high-intent non-buyers per minute, with tier and browse style |
| `sql/04_agent_and_actions.sql` | The win-back agent and the table of its decisions |
| `sql/05_owner_briefings.sql` | The owner briefing agent |
| `sql/earlier_versions/` | Earlier versions (top 3 shoppers, simpler policy), kept for reference |
| `deploy.sh` | Runs the five SQL files in order with the Confluent CLI |
| `owner-app/` | Live owner dashboard that reads from Lightning Tables, with a serverless proxy that keeps API keys out of the browser |
| `demo/index.html` | The [live demo](https://revenue-rescue-demo.vercel.app/): replay of real decisions from a test run of the earlier (top 3) version |

## Running it

You need a Confluent Cloud environment with a Kafka cluster and a Flink compute pool in the same region. The data comes from the built-in `examples.marketplace` streams, so you don't need any connectors.

```bash
confluent login
./deploy.sh <environment-id> <kafka-cluster-id> <flink-compute-pool-id>
```

You can also paste the five SQL files into a Flink SQL workspace in order, one statement at a time. The `INSERT` and `CREATE TABLE AS` statements keep running as streaming jobs.

Then turn on Lightning Tables for `recovery_actions_v3` and `owner_briefings` (Cluster > Lightning Tables) and check the output:

```sql
SELECT * FROM recovery_actions_v3;
SELECT * FROM owner_briefings;
```

The first results show up after a couple of minutes. The revenue forecast needs about 10 windows of history before it starts flagging anything.

**Owner dashboard:** deploy `owner-app/` to Vercel and set `LIGHTNING_API_KEY`, `LIGHTNING_API_SECRET`, `CONFLUENT_ENV_ID` and `CONFLUENT_CLUSTER_ID` (and `LIGHTNING_URL` if you're not in `ap-southeast-2`). Without credentials, it shows sample data.

## What I'd do next

- **Use real store data.** Send storefront events from a Shopify web pixel and order webhooks into Confluent with a webhook source connector, create discount codes through the Shopify Admin API, and send messages through the store's email or SMS tool.
- **Measure real conversions.** Track whether contacted shoppers actually came back and bought, and compare that with a holdout group to test the agent's conversion estimates.
- **Stop repeat contact.** Don't contact the same shopper more than once within a set time.
