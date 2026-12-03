-- Second agent: every 2 minutes, a plain-English briefing for the store owner.
CREATE AGENT `owner_briefing_agent`
USING MODEL `rescue_llm`
USING PROMPT 'You brief the owner of a multi-site online retailer on what the revenue recovery agent did in the last 2 minutes. You get counts from Flink: shoppers caught, actions sent, HOT shoppers, comparison shoppers, deep readers, free-shipping offers, average discount, revenue at risk, expected recovered revenue and the live revenue status. Write for a busy owner: plain words, real numbers, no hype.
Reply with exactly these 3 labeled lines, plain text, no markdown:
Headline: [under 12 words, the single most important point]
Summary: [two sentences with the key numbers]
Recommendation: [one concrete action for the owner, e.g. adjust a discount cap, stock check, campaign tweak]'
WITH ('max_iterations' = '3');

CREATE TABLE `owner_briefings` DISTRIBUTED INTO 1 BUCKETS WITH ('changelog.mode' = 'append') AS
WITH ra AS (
  SELECT action, incentive, discount_pct, expected_conversion_pct, live_aov, revenue_status, intent_tier, browse_style, `$rowtime` AS event_time
  FROM `recovery_actions_v3`
), w AS (
  SELECT window_start, window_end,
    COUNT(*) AS shoppers_caught,
    SUM(CASE WHEN action <> 'NO ACTION' THEN 1 ELSE 0 END) AS actions_sent,
    SUM(CASE WHEN intent_tier = 'HOT' THEN 1 ELSE 0 END) AS hot_shoppers,
    SUM(CASE WHEN browse_style = 'COMPARISON_SHOPPER' THEN 1 ELSE 0 END) AS comparison_shoppers,
    SUM(CASE WHEN browse_style = 'DEEP_READER' THEN 1 ELSE 0 END) AS deep_readers,
    SUM(CASE WHEN incentive = 'FREE SHIPPING' THEN 1 ELSE 0 END) AS free_shipping_offers,
    ROUND(AVG(CAST(discount_pct AS DOUBLE)), 1) AS avg_discount_pct,
    ROUND(SUM(live_aov), 2) AS revenue_at_risk,
    ROUND(SUM(live_aov * COALESCE(expected_conversion_pct, 0) / 100.0 * (1 - COALESCE(discount_pct, 0) / 100.0)), 2) AS expected_recovered,
    MAX(revenue_status) AS revenue_status
  FROM TABLE(TUMBLE(TABLE ra, DESCRIPTOR(event_time), INTERVAL '2' MINUTE))
  GROUP BY window_start, window_end
)
SELECT w.window_start, w.window_end, w.shoppers_caught, w.actions_sent, w.hot_shoppers, w.comparison_shoppers, w.deep_readers, w.free_shipping_offers,
  w.avg_discount_pct, w.revenue_at_risk, w.expected_recovered, w.revenue_status,
  TRIM(REGEXP_EXTRACT(CAST(response AS STRING), 'Headline:\s*([^\n]+)', 1)) AS headline,
  TRIM(REGEXP_EXTRACT(CAST(response AS STRING), 'Summary:\s*([^\n]+)', 1)) AS summary,
  TRIM(REGEXP_EXTRACT(CAST(response AS STRING), 'Recommendation:\s*([\s\S]+?)$', 1)) AS recommendation
FROM w,
LATERAL TABLE(AI_RUN_AGENT(`owner_briefing_agent`,
  CONCAT('Last 2 minutes: ', CAST(w.shoppers_caught AS STRING), ' high-intent non-buyers caught, ', CAST(w.actions_sent AS STRING), ' actions sent, ',
         CAST(w.hot_shoppers AS STRING), ' HOT, ', CAST(w.comparison_shoppers AS STRING), ' comparison shoppers, ', CAST(w.deep_readers AS STRING), ' deep readers, ',
         CAST(w.free_shipping_offers AS STRING), ' free-shipping offers, average discount ', COALESCE(CAST(w.avg_discount_pct AS STRING), '0'), ' percent, revenue at risk ',
         CAST(w.revenue_at_risk AS STRING), ', expected recovered ', CAST(w.expected_recovered AS STRING), ', revenue status ', COALESCE(w.revenue_status, 'NORMAL'), '.'),
  MAP['debug', 'true']));
