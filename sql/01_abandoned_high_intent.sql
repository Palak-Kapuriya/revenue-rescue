-- Job 1: find the 3 highest-intent shoppers per minute who browsed but did not buy.
-- 1-minute TUMBLE windows on clicks and orders, LEFT window join, window Top-N.
CREATE TABLE `abandoned_high_intent` (
  window_start TIMESTAMP(3),
  window_end TIMESTAMP(3),
  customer_id INT,
  intent_rank BIGINT,
  clicks BIGINT,
  total_view_sec INT
) DISTRIBUTED INTO 1 BUCKETS WITH ('changelog.mode' = 'append');

INSERT INTO `abandoned_high_intent`
SELECT window_start, window_end, customer_id, rn AS intent_rank, clicks, total_view_sec FROM (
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
) WHERE rn <= 3;
