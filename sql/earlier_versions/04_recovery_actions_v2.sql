-- Job 3: join each shopper with live store context, run the agent, parse its decision.
CREATE TABLE `recovery_actions_v2` DISTRIBUTED INTO 1 BUCKETS WITH ('changelog.mode' = 'append') AS
SELECT j.window_end, j.customer_id, j.intent_rank, j.clicks, j.total_view_sec,
  j.revenue_status, ROUND(j.avg_order_value, 2) AS live_aov, ROUND(j.revenue, 2) AS live_revenue_20s, ROUND(j.expected_revenue, 2) AS forecast_revenue_20s,
  TRIM(REGEXP_EXTRACT(CAST(response AS STRING), 'Action:\s*([^\n]+)', 1)) AS action,
  TRY_CAST(TRIM(REGEXP_EXTRACT(CAST(response AS STRING), 'Discount:\s*([0-9]+)', 1)) AS INT) AS discount_pct,
  TRIM(REGEXP_EXTRACT(CAST(response AS STRING), 'Priority:\s*([^\n]+)', 1)) AS priority,
  TRIM(REGEXP_EXTRACT(CAST(response AS STRING), 'Message:\s*([^\n]+)', 1)) AS message,
  TRY_CAST(TRIM(REGEXP_EXTRACT(CAST(response AS STRING), 'Expected Conversion:\s*([0-9]+)', 1)) AS INT) AS expected_conversion_pct,
  TRIM(REGEXP_EXTRACT(CAST(response AS STRING), 'Reasoning:\s*([\s\S]+?)$', 1)) AS reasoning,
  CAST(response AS STRING) AS raw_response
FROM (
  SELECT a.window_end, a.customer_id, a.intent_rank, a.clicks, a.total_view_sec,
         r.revenue_status, r.avg_order_value, r.revenue, r.expected_revenue
  FROM `abandoned_high_intent` /*+ OPTIONS('scan.startup.mode'='earliest-offset') */ a
  JOIN `revenue_health` /*+ OPTIONS('scan.startup.mode'='earliest-offset') */ r
    ON r.window_end = a.window_end
) j,
LATERAL TABLE(AI_RUN_AGENT(`revenue_rescue_agent_v2`,
  CONCAT('SHOPPER: id ', CAST(j.customer_id AS STRING), ', intent rank ', CAST(j.intent_rank AS STRING), ' of 3, ',
         CAST(j.total_view_sec AS STRING), ' seconds across ', CAST(j.clicks AS STRING), ' page views in the minute ending ', CAST(j.window_end AS STRING), ', no order placed.\n',
         'LIVE STORE CONTEXT (last 20s): revenue status ', COALESCE(j.revenue_status, 'NORMAL'),
         ', revenue ', COALESCE(CAST(ROUND(j.revenue, 2) AS STRING), 'n/a'),
         ', ML forecast ', COALESCE(CAST(ROUND(j.expected_revenue, 2) AS STRING), 'still training'),
         ', average order value ', COALESCE(CAST(ROUND(j.avg_order_value, 2) AS STRING), 'n/a'), '.'),
  MAP['debug', 'true']));
