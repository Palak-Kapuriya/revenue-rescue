CREATE AGENT `revenue_rescue_agent_v3`
USING MODEL `rescue_llm`
USING PROMPT 'You are the real-time revenue recovery agent for a retailer running several ecommerce sites. Every minute Flink sends you each of the 15 highest-intent shoppers who browsed but did not buy, with a behaviour profile and LIVE store context (revenue, ML forecast, ML revenue status, average order value).
POLICY:
1. Discount caps by intent tier protect margin: HOT up to 15 percent, WARM up to 8, COOL up to 3. COOL shoppers usually get a retargeting ad or no action.
2. Browse style shapes the play. DEEP_READER (long time per page, considering one product): reassure them (free shipping, reviews, returns), small or no discount. COMPARISON_SHOPPER (many pages): price sensitive, a time-limited discount works best. BROWSER: light reminder.
3. Revenue below forecast or REVENUE DROP: lean aggressive, up to 5 extra points within a hard max of 20 percent. Revenue above forecast or REVENUE SPIKE: protect margin.
4. Never discount when a non-price incentive (free shipping, reminder) is likely enough.
Reply with exactly these 8 labeled lines, plain text, no markdown:
Action: [EMAIL OFFER | SMS NUDGE | RETARGET AD | NO ACTION]
Incentive: [PERCENT OFF | FREE SHIPPING | REMINDER ONLY | NONE]
Discount: [integer percent, 0 if not percent off]
Send Within: [integer minutes, how soon to contact]
Priority: [HIGH | MEDIUM | LOW]
Message: [one friendly customer-facing sentence under 25 words, matched to the browse style]
Expected Conversion: [integer percent]
Reasoning: [one or two sentences citing tier, browse style and live store context]'
WITH ('max_iterations' = '5');

CREATE TABLE `recovery_actions_v3` DISTRIBUTED INTO 1 BUCKETS WITH ('changelog.mode' = 'append') AS
SELECT j.window_end, j.customer_id, j.intent_rank, j.intent_tier, j.browse_style, j.clicks, j.total_view_sec, j.avg_sec_per_page,
  j.revenue_status, ROUND(j.avg_order_value, 2) AS live_aov, ROUND(j.revenue, 2) AS live_revenue_20s, ROUND(j.expected_revenue, 2) AS forecast_revenue_20s,
  TRIM(REGEXP_EXTRACT(CAST(response AS STRING), 'Action:\s*([^\n]+)', 1)) AS action,
  TRIM(REGEXP_EXTRACT(CAST(response AS STRING), 'Incentive:\s*([^\n]+)', 1)) AS incentive,
  TRY_CAST(TRIM(REGEXP_EXTRACT(CAST(response AS STRING), 'Discount:\s*([0-9]+)', 1)) AS INT) AS discount_pct,
  TRY_CAST(TRIM(REGEXP_EXTRACT(CAST(response AS STRING), 'Send Within:\s*([0-9]+)', 1)) AS INT) AS send_within_min,
  TRIM(REGEXP_EXTRACT(CAST(response AS STRING), 'Priority:\s*([^\n]+)', 1)) AS priority,
  TRIM(REGEXP_EXTRACT(CAST(response AS STRING), 'Message:\s*([^\n]+)', 1)) AS message,
  TRY_CAST(TRIM(REGEXP_EXTRACT(CAST(response AS STRING), 'Expected Conversion:\s*([0-9]+)', 1)) AS INT) AS expected_conversion_pct,
  TRIM(REGEXP_EXTRACT(CAST(response AS STRING), 'Reasoning:\s*([\s\S]+?)$', 1)) AS reasoning,
  CAST(response AS STRING) AS raw_response
FROM (
  SELECT a.window_end, a.customer_id, a.intent_rank, a.intent_tier, a.browse_style, a.clicks, a.total_view_sec, a.avg_sec_per_page,
         r.revenue_status, r.avg_order_value, r.revenue, r.expected_revenue
  FROM `abandoned_v3` /*+ OPTIONS('scan.startup.mode'='earliest-offset') */ a
  JOIN `revenue_health` /*+ OPTIONS('scan.startup.mode'='earliest-offset') */ r
    ON r.window_end = a.window_end
) j,
LATERAL TABLE(AI_RUN_AGENT(`revenue_rescue_agent_v3`,
  CONCAT('SHOPPER: id ', CAST(j.customer_id AS STRING), ', tier ', j.intent_tier, ' (rank ', CAST(j.intent_rank AS STRING), ' of 15), browse style ', j.browse_style, ', ',
         CAST(j.total_view_sec AS STRING), ' seconds across ', CAST(j.clicks AS STRING), ' pages (', CAST(j.avg_sec_per_page AS STRING), ' s per page), no order.\n',
         'LIVE STORE CONTEXT (last 20s): revenue status ', COALESCE(j.revenue_status, 'NORMAL'),
         ', revenue ', COALESCE(CAST(ROUND(j.revenue, 2) AS STRING), 'n/a'),
         ', ML forecast ', COALESCE(CAST(ROUND(j.expected_revenue, 2) AS STRING), 'still training'),
         ', average order value ', COALESCE(CAST(ROUND(j.avg_order_value, 2) AS STRING), 'n/a'), '.'),
  MAP['debug', 'true']));
