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
  nickname      VARCHAR(64)  NULL,
  created_at    DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP,
  updated_at    DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
  UNIQUE KEY uk_phone (phone),
  UNIQUE KEY uk_client_id (client_id)
) ENGINE=InnoDB COMMENT='App 用户';

-- 档口申请（用户提交网商园链接）
CREATE TABLE IF NOT EXISTS stall_applications (
  id            BIGINT UNSIGNED NOT NULL AUTO_INCREMENT PRIMARY KEY,
  user_id       BIGINT UNSIGNED NOT NULL,
  stall_url     VARCHAR(512) NOT NULL,
  stall_id      VARCHAR(32)  NULL COMMENT '从 URL 解析的数字档口 ID',
  remark        VARCHAR(255) NULL,
  status        ENUM('pending','collecting','approved','rejected') NOT NULL DEFAULT 'pending',
  admin_message VARCHAR(512) NULL,
  submitted_at  DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  updated_at    DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
  KEY idx_user (user_id),
  KEY idx_status (status),
  CONSTRAINT fk_stall_user FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE
) ENGINE=InnoDB COMMENT='档口采集申请';

-- 商品（管理员上传，按用户+货号去重）
CREATE TABLE IF NOT EXISTS user_products (
  id         BIGINT UNSIGNED NOT NULL AUTO_INCREMENT PRIMARY KEY,
  user_id    BIGINT UNSIGNED NOT NULL,
  code       VARCHAR(128) NOT NULL COMMENT '货号',
  price      DECIMAL(12,2) NOT NULL DEFAULT 0 COMMENT '批价/批发价',
  created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  updated_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
  UNIQUE KEY uk_user_code (user_id, code),
  KEY idx_user (user_id),
  CONSTRAINT fk_prod_user FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE
) ENGINE=InnoDB COMMENT='用户商品库（平台下发）';

-- 可选：管理员账号（简单后台）
CREATE TABLE IF NOT EXISTS admins (
  id            BIGINT UNSIGNED NOT NULL AUTO_INCREMENT PRIMARY KEY,
  username      VARCHAR(64) NOT NULL,
  password_hash VARCHAR(255) NOT NULL,
  created_at    DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  UNIQUE KEY uk_username (username)
) ENGINE=InnoDB COMMENT='后台管理员';
