// Serverless proxy to Confluent Lightning Tables (keeps the API key off the browser).
// Env vars: LIGHTNING_API_KEY, LIGHTNING_API_SECRET, CONFLUENT_ENV_ID, CONFLUENT_CLUSTER_ID, LIGHTNING_URL (optional, defaults to ap-southeast-2)
const QUERIES = {
  actions: "SELECT window_end, customer_id, intent_rank, intent_tier, browse_style, total_view_sec, clicks, revenue_status, live_aov, live_revenue_20s, forecast_revenue_20s, action, incentive, discount_pct, send_within_min, priority, message, expected_conversion_pct, reasoning FROM `recovery_actions_v3` ORDER BY window_end DESC LIMIT 150",
  briefings: "SELECT window_end, shoppers_caught, actions_sent, hot_shoppers, comparison_shoppers, deep_readers, free_shipping_offers, avg_discount_pct, revenue_at_risk, expected_recovered, revenue_status, headline, summary, recommendation FROM `owner_briefings` ORDER BY window_end DESC LIMIT 10",
  revenue: "SELECT window_end, orders, revenue, avg_order_value, expected_revenue, revenue_status FROM `revenue_health` ORDER BY window_end DESC LIMIT 45"
};

module.exports = async (req, res) => {
  const name = (req.query && req.query.q) || "actions";
  const sql = QUERIES[name];
  if (!sql) return res.status(400).json({ error: "unknown query" });
  const { LIGHTNING_API_KEY: key, LIGHTNING_API_SECRET: secret, CONFLUENT_ENV_ID: envId, CONFLUENT_CLUSTER_ID: clusterId } = process.env;
  if (!key || !secret || !envId || !clusterId) return res.status(503).json({ error: "Lightning not configured" });
  try {
    const r = await fetch(process.env.LIGHTNING_URL || "https://sql.ap-southeast-2.aws.confluent.cloud/query/v1", {
      method: "POST",
      headers: {
        Accept: "application/json",
        "Content-Type": "application/json",
        Authorization: "Basic " + Buffer.from(key + ":" + secret).toString("base64")
      },
      body: JSON.stringify({
        catalog_name: envId,
        database_name: clusterId,
        query: sql
      })
    });
    const body = await r.json();
    if (!r.ok) return res.status(r.status).json({ error: body });
    const cols = body.result.schema.columns.map(c => c.name);
    const rows = (body.result.data || []).map(row => Object.fromEntries(cols.map((c, i) => [c, row[i]])));
    res.setHeader("Cache-Control", "no-store");
    res.status(200).json({ rows, fetched_at: new Date().toISOString() });
  } catch (e) {
    res.status(502).json({ error: String(e) });
  }
};
