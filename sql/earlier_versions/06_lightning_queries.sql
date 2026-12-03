-- Lightning Tables are enabled on recovery_actions_v2, recovery_actions and revenue_health
-- (Cluster > Lightning Tables > Add Lightning Table). Apps then query them in milliseconds:
SELECT * FROM `recovery_actions_v2` WHERE priority = 'HIGH' LIMIT 50;
SELECT * FROM `revenue_health` WHERE revenue_status <> 'NORMAL' LIMIT 50;
