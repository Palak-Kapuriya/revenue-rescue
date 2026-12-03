-- v3: 15 shoppers per minute instead of 3, with intent tiers and a browse-style profile.
CREATE TABLE `abandoned_v3` (
  window_start TIMESTAMP(3),
  window_end TIMESTAMP(3),
  customer_id INT,
  intent_rank BIGINT,
  intent_tier STRING,
  clicks BIGINT,
  total_view_sec INT,
  avg_sec_per_page DOUBLE,
  browse_style STRING
) DISTRIBUTED INTO 1 BUCKETS WITH ('changelog.mode' = 'append');

INSERT INTO `abandoned_v3`
SELECT window_start, window_end, customer_id, rn AS intent_rank,
  CASE WHEN rn <= 3 THEN 'HOT' WHEN rn <= 8 THEN 'WARM' ELSE 'COOL' END AS intent_tier,
  clicks, total_view_sec,
  ROUND(CAST(total_view_sec AS DOUBLE) / clicks, 1) AS avg_sec_per_page,
  CASE WHEN CAST(total_view_sec AS DOUBLE) / clicks >= 70 THEN 'DEEP_READER'
       WHEN clicks >= 6 THEN 'COMPARISON_SHOPPER'
       ELSE 'BROWSER' END AS browse_style
FROM (
  SELECT *, ROW_NUMBER() OVER (PARTITION BY window_start, window_end ORDER BY total_view_sec DESC) AS rn
  FROM (
    SELECT c.window_start, c.window_end, c.user_id AS customer_id, c.clicks, c.total_view_sec, COALESCE(o.orders, 0) AS orders
    FROM (
      SELECT window_start, window_end, user_id, COUNT(*) AS clicks, SUM(view_time) AS total_view_sec
      FROM TABLE(TUMBLE(TABLE `examples`.`marketplace`.`clicks`, DESCRIPTOR(`$rowtime`), INTERVAL '1' MINUTE))
      GROUP BY window_start, window_end, user_id
    ) c
    LEFT JOIN (
      SELECT window_start, window_end, customer_id, COUNT(*) AS orders
      FROM TABLE(TUMBLE(TABLE `examples`.`marketplace`.`orders`, DESCRIPTOR(`$rowtime`), INTERVAL '1' MINUTE))
      GROUP BY window_start, window_end, customer_id
    ) o
    ON c.user_id = o.customer_id AND c.window_start = o.window_start AND c.window_end = o.window_end
  ) WHERE orders = 0
) WHERE rn <= 15;
