-- 015_drop_stall_wsy.sql
-- 网商园档口申请 / 用户商品库 相关功能已下线，
-- 客户端、后端路由、文档已全部移除，此处清理相关数据表。
--
-- 部署时按顺序执行：
--   mysql -u <user> -p <db> < migrations/015_drop_stall_wsy.sql
--
-- 若服务器仍依赖这些表的历史数据，请在执行前手动 dump：
--   mysqldump <db> stall_applications user_products > backup_stall_wsy.sql

DROP TABLE IF EXISTS stall_applications;
DROP TABLE IF EXISTS user_products;
