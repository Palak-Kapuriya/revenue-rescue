-- Job 2: live revenue every 20 seconds, checked against an ML forecast.
CREATE TABLE `revenue_health` (
  window_start TIMESTAMP(3),
  window_end TIMESTAMP(3),
  orders BIGINT,
  revenue DOUBLE,
  avg_order_value DOUBLE,
  expected_revenue DOUBLE,
  revenue_status STRING
) DISTRIBUTED INTO 1 BUCKETS WITH ('changelog.mode' = 'append');

INSERT INTO `revenue_health`
SELECT window_start, window_end, orders, revenue, avg_order_value,
  r.forecast_value AS expected_revenue,
  CASE WHEN r.is_anomaly AND r.actual_value < r.lower_bound THEN 'REVENUE DROP'
       WHEN r.is_anomaly AND r.actual_value > r.upper_bound THEN 'REVENUE SPIKE'
       ELSE 'NORMAL' END AS revenue_status
FROM (
  SELECT *, ML_DETECT_ANOMALIES(revenue, window_time,
      JSON_OBJECT('minTrainingSize' VALUE 10, 'confidencePercentage' VALUE 99.0))
    OVER (ORDER BY window_time RANGE BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW) AS r
  FROM (
    SELECT window_start, window_end, window_time, COUNT(*) AS orders,
           SUM(price) AS revenue, AVG(price) AS avg_order_value
    FROM TABLE(TUMBLE(TABLE `examples`.`marketplace`.`orders`, DESCRIPTOR(`$rowtime`), INTERVAL '20' SECOND))
    GROUP BY window_start, window_end, window_time
  )
);
