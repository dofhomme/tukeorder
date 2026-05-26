-- 记录账号最后一次登录的设备类型（mobile / desktop），用于单设备登录互踢提示
-- MySQL 5.7 不支持 ADD COLUMN IF NOT EXISTS，请用 tool/run_migration_016_remote.sh 在服务器执行
ALTER TABLE users
  ADD COLUMN last_login_device VARCHAR(16) NULL
    COMMENT 'mobile=手机端 desktop=电脑端' AFTER client_id;
