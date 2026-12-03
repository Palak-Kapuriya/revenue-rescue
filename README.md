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

- `sql/02_revenue_health.sql`: revenue + anomaly detection
- `sql/03_model_and_agent.sql`: the Confluent hosted Claude model
- `sql/07_v3_more_shoppers_and_profiles.sql`: finds the shoppers
- `sql/08_v3_agent_and_actions.sql`: the agent and its decisions
- `sql/09_owner_briefings.sql`: the owner briefing agent
- `owner-app/`: a small live dashboard for the store owner (reads Lightning Tables)
- `demo/index.html`: replay of real decisions from a test run

The other SQL files are earlier versions I kept for reference.

## Running it

Create a Confluent Cloud cluster and a Flink compute pool in the same AWS region, then run the files above in a SQL workspace. Data comes from the built-in `examples.marketplace` streams, so nothing else is needed. Turn on Lightning Tables for `recovery_actions_v3` and `owner_briefings`.

## Results

In a 10 minute live run the agent acted within a minute of each shopper leaving, found about $1,600 of revenue at risk and around $407 in expected recovered revenue, with an average discount of 7.9%. These are based on the agent's own conversion estimates, so the next step is an A/B test.

## Using it with Shopify

Send storefront events from a Shopify web pixel and order webhooks into Confluent with a webhook source connector, then create discount codes through the Shopify Admin API and send messages through the store's email or SMS tool.
