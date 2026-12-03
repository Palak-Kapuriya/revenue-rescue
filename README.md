# revenue-rescue

Catching online shoppers who browse a lot but leave without buying, and winning them back while they're still interested. Built on Confluent Cloud for Streamhouse AI Day, Dec 2026.

## Why

I'm a software engineer working on several ecommerce sites. Plenty of shoppers spend ages on the site and leave without buying, and we usually only find out the next day. The usual fix is a generic discount email hours later, which is too late and gives away margin.

## How it works

- Every minute, Flink joins clicks and orders and picks the 15 shoppers who spent the most time on site without buying. They're ranked HOT, WARM or COOL and tagged by how they browse (deep reader, comparison shopper, browser).
- Every 20 seconds, Flink sums revenue and runs `ML_DETECT_ANOMALIES` to forecast it and flag drops or spikes.
- A Claude streaming agent (Confluent hosted) decides what to do for each shopper: a discount, free shipping, a reminder or nothing. Discounts are capped by tier, and it pushes harder when revenue is below forecast.
- A second agent writes the owner a short briefing every 2 minutes.
- The results go to Lightning Tables, so other apps can query them, and they're also available over MCP.

![Stream lineage](docs/stream-lineage.png)

## Files

- `sql/01_revenue_health.sql`: revenue every 20s + anomaly detection
- `sql/02_model.sql`: the Confluent hosted Claude model
- `sql/03_shoppers.sql`: finds the 15 high intent shoppers each minute
- `sql/04_agent_and_actions.sql`: the agent and its decisions
- `sql/05_owner_briefings.sql`: the owner briefing agent
- `deploy.sh`: runs all of the above in order with the Confluent CLI
- `owner-app/`: a small live dashboard for the store owner (reads Lightning Tables)
- `demo/index.html`: replay of real decisions from a test run
- `sql/earlier_versions/`: first versions, kept for reference

## Deploying

You need a Confluent Cloud environment with a Kafka cluster and a Flink compute pool in the same AWS region. Data comes from the built-in `examples.marketplace` streams, so no connectors are needed.

```bash
confluent login
./deploy.sh <environment-id> <kafka-cluster-id> <flink-compute-pool-id>
```

Or paste the five files into a Flink SQL workspace in order, one statement at a time. The INSERT and CREATE TABLE AS statements keep running as streaming jobs.

Then turn on Lightning Tables for `recovery_actions_v3` and `owner_briefings` (Cluster > Lightning Tables) and check:

```sql
SELECT * FROM recovery_actions_v3;
SELECT * FROM owner_briefings;
```

First results show up after a couple of minutes. The revenue forecast needs about 10 windows of history before it starts flagging anything.

## Results

In a 10 minute live run the agent acted within a minute of each shopper leaving, found about $1,600 of revenue at risk and around $407 in expected recovered revenue, with an average discount of 7.9%. These are based on the agent's own conversion estimates, so the next step is an A/B test.

## Using it with Shopify

Send storefront events from a Shopify web pixel and order webhooks into Confluent with a webhook source connector, then create discount codes through the Shopify Admin API and send messages through the store's email or SMS tool.
