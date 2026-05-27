-- 团队退包登记云端同步（V1.0.43+ 启用）
-- 设计要点：
-- 1. 以 cloud_uid 作为业务唯一键（客户端生成 UUID），支持多设备 upsert
-- 2. 团队成员之间数据共享：owner_user_id 标识团队（老板），所有成员都能拉全表
-- 3. 软删通过 deleted_at 字段同步到云端；硬删走 DELETE
-- 4. 跟踪 creator_user_id / phone / display_name 用于 UI 展示创建人

USE tukorder;

CREATE TABLE IF NOT EXISTS team_return_packages (
  id                  BIGINT UNSIGNED NOT NULL AUTO_INCREMENT PRIMARY KEY,
  owner_user_id       BIGINT UNSIGNED NOT NULL COMMENT '团队老板用户 id',
  cloud_uid           VARCHAR(64) NOT NULL COMMENT '客户端生成的业务唯一键',
  creator_user_id     BIGINT UNSIGNED NULL COMMENT '创建人 id（首条 upsert 时写入，后续不动）',
  creator_phone       VARCHAR(20) NULL,
  creator_name        VARCHAR(64) NULL,
  tracking_no         VARCHAR(128) NOT NULL,
  carrier             VARCHAR(64)  NULL,
  package_count       INT NOT NULL DEFAULT 1,
  items_json          MEDIUMTEXT   NULL COMMENT 'JSON 数组：[{code,qty,name}]',
  remark              VARCHAR(500) NULL,
  is_handled          TINYINT NOT NULL DEFAULT 0,
  handled_at          DATETIME NULL,
  client_created_at   DATETIME NULL COMMENT '客户端原始 createdAt（保留时区）',
  client_updated_at   DATETIME NULL,
  deleted_at          DATETIME NULL COMMENT '软删时间（NULL 表示活跃）',
  created_at          DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  updated_at          DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
  UNIQUE KEY uk_owner_uid (owner_user_id, cloud_uid),
  KEY idx_owner_created (owner_user_id, deleted_at, created_at),
  KEY idx_creator (creator_user_id),
  CONSTRAINT fk_team_rp_owner FOREIGN KEY (owner_user_id) REFERENCES users(id) ON DELETE CASCADE
) ENGINE=InnoDB COMMENT='团队退包登记（成员共享）';
