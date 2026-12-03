-- Job 4: business impact per minute, computed in Flink (not by the model).
CREATE TABLE `rescue_kpis` AS
WITH ra AS (
  SELECT action, discount_pct, expected_conversion_pct, live_aov, revenue_status, `$rowtime` AS event_time
  FROM `recovery_actions_v2`
)
SELECT window_start, window_end,
  COUNT(*) AS shoppers_targeted,
  SUM(CASE WHEN action <> 'NO ACTION' THEN 1 ELSE 0 END) AS actions_sent,
  ROUND(SUM(live_aov), 2) AS revenue_at_risk,
  ROUND(SUM(live_aov * COALESCE(expected_conversion_pct, 0) / 100.0 * (1 - COALESCE(discount_pct, 0) / 100.0)), 2) AS expected_recovered_revenue,
  ROUND(AVG(CAST(discount_pct AS DOUBLE)), 1) AS avg_discount_pct,
  MAX(revenue_status) AS revenue_status
FROM TABLE(TUMBLE(TABLE ra, DESCRIPTOR(event_time), INTERVAL '1' MINUTE))
GROUP BY window_start, window_end;
