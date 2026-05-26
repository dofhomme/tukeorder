-- 图可开单打印 · 平台数据库（MariaDB 10.x / MySQL 5.7+）
-- 字符集务必 utf8mb4

CREATE DATABASE IF NOT EXISTS tukorder
  DEFAULT CHARACTER SET utf8mb4
  DEFAULT COLLATE utf8mb4_unicode_ci;

USE tukorder;

-- 用户（App 注册登录）
CREATE TABLE IF NOT EXISTS users (
  id            BIGINT UNSIGNED NOT NULL AUTO_INCREMENT PRIMARY KEY,
  phone         VARCHAR(20)  NOT NULL COMMENT '手机号/登录名',
  password_hash VARCHAR(255) NOT NULL,
  client_id     VARCHAR(64)  NOT NULL COMMENT 'App 本机 UUID，与设备绑定',
  last_login_device VARCHAR(16) NULL COMMENT 'mobile=手机端 desktop=电脑端',
  nickname      VARCHAR(64)  NULL,
  created_at    DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP,
  updated_at    DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
  UNIQUE KEY uk_phone (phone),
  UNIQUE KEY uk_client_id (client_id)
) ENGINE=InnoDB COMMENT='App 用户';

-- 团队商品/订单/设置等业务表请见 schema_team.sql 与 migrations/*.sql。

-- 可选：管理员账号（简单后台）
CREATE TABLE IF NOT EXISTS admins (
  id            BIGINT UNSIGNED NOT NULL AUTO_INCREMENT PRIMARY KEY,
  username      VARCHAR(64) NOT NULL,
  password_hash VARCHAR(255) NOT NULL,
  created_at    DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  UNIQUE KEY uk_username (username)
) ENGINE=InnoDB COMMENT='后台管理员';
