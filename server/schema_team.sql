-- 团队功能扩展（在 tukorder 库上执行）
USE tukorder;

CREATE TABLE IF NOT EXISTS team_members (
  id              BIGINT UNSIGNED NOT NULL AUTO_INCREMENT PRIMARY KEY,
  owner_user_id   BIGINT UNSIGNED NOT NULL COMMENT '老板用户 id',
  member_user_id  BIGINT UNSIGNED NOT NULL COMMENT '成员用户 id',
  display_name    VARCHAR(64)  NULL COMMENT '成员显示名',
  created_at      DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP,
  UNIQUE KEY uk_member (member_user_id),
  KEY idx_owner (owner_user_id),
  CONSTRAINT fk_team_owner FOREIGN KEY (owner_user_id) REFERENCES users(id) ON DELETE CASCADE,
  CONSTRAINT fk_team_member FOREIGN KEY (member_user_id) REFERENCES users(id) ON DELETE CASCADE
) ENGINE=InnoDB COMMENT='团队成员';

CREATE TABLE IF NOT EXISTS team_shop_settings (
  owner_user_id BIGINT UNSIGNED NOT NULL PRIMARY KEY,
  shop_name     VARCHAR(128) NOT NULL DEFAULT '',
  address       VARCHAR(255) NULL,
  phone         VARCHAR(32)  NULL,
  footer        VARCHAR(255) NULL,
  logo_base64   MEDIUMTEXT   NULL COMMENT '店铺 Logo Base64',
  updated_at    DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
  CONSTRAINT fk_team_shop_owner FOREIGN KEY (owner_user_id) REFERENCES users(id) ON DELETE CASCADE
) ENGINE=InnoDB COMMENT='店铺设置（老板维护，成员只读）';

CREATE TABLE IF NOT EXISTS team_products (
  id            BIGINT UNSIGNED NOT NULL AUTO_INCREMENT PRIMARY KEY,
  owner_user_id BIGINT UNSIGNED NOT NULL,
  code          VARCHAR(128) NOT NULL,
  name          VARCHAR(255) NOT NULL DEFAULT '',
  spec          VARCHAR(128) NULL,
  unit          VARCHAR(32)  NULL,
  price         DECIMAL(12,2) NOT NULL DEFAULT 0,
  cost          DECIMAL(12,2) NULL,
  category      VARCHAR(64)  NULL,
  stock         INT          NULL,
  barcode       VARCHAR(64)  NULL,
  remark        VARCHAR(255) NULL,
  updated_at    DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
  UNIQUE KEY uk_owner_code (owner_user_id, code),
  KEY idx_owner (owner_user_id),
  CONSTRAINT fk_team_prod_owner FOREIGN KEY (owner_user_id) REFERENCES users(id) ON DELETE CASCADE
) ENGINE=InnoDB COMMENT='团队商品库（老板上传，成员同步）';

CREATE TABLE IF NOT EXISTS team_orders (
  id               BIGINT UNSIGNED NOT NULL AUTO_INCREMENT PRIMARY KEY,
  owner_user_id    BIGINT UNSIGNED NOT NULL,
  creator_user_id  BIGINT UNSIGNED NOT NULL,
  creator_phone    VARCHAR(20)  NULL,
  creator_name     VARCHAR(64)  NULL,
  order_no         VARCHAR(64)  NOT NULL,
  customer_name    VARCHAR(128) NULL,
  customer_phone   VARCHAR(32)  NULL,
  remark           VARCHAR(255) NULL,
  total_amount     DECIMAL(12,2) NOT NULL DEFAULT 0,
  total_quantity   INT NOT NULL DEFAULT 0,
  items_json       MEDIUMTEXT NOT NULL,
  created_at       DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  UNIQUE KEY uk_owner_order (owner_user_id, order_no),
  KEY idx_creator (creator_user_id),
  KEY idx_owner_created (owner_user_id, created_at),
  CONSTRAINT fk_team_ord_owner FOREIGN KEY (owner_user_id) REFERENCES users(id) ON DELETE CASCADE,
  CONSTRAINT fk_team_ord_creator FOREIGN KEY (creator_user_id) REFERENCES users(id) ON DELETE CASCADE
) ENGINE=InnoDB COMMENT='团队订单（终端上传）';

CREATE TABLE IF NOT EXISTS team_product_categories (
  id            BIGINT UNSIGNED NOT NULL AUTO_INCREMENT PRIMARY KEY,
  owner_user_id BIGINT UNSIGNED NOT NULL,
  name          VARCHAR(64)  NOT NULL,
  sort_order    INT          NOT NULL DEFAULT 0,
  updated_at    DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
  UNIQUE KEY uk_owner_cat (owner_user_id, name),
  KEY idx_owner (owner_user_id),
  CONSTRAINT fk_team_cat_owner FOREIGN KEY (owner_user_id) REFERENCES users(id) ON DELETE CASCADE
) ENGINE=InnoDB COMMENT='商品分类（老板维护，成员同步）';

CREATE TABLE IF NOT EXISTS team_app_prefs (
  owner_user_id BIGINT UNSIGNED NOT NULL PRIMARY KEY,
  prefs_json    MEDIUMTEXT   NOT NULL COMMENT 'JSON：客户、打印、蓝牙等',
  updated_at    DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
  CONSTRAINT fk_team_prefs_owner FOREIGN KEY (owner_user_id) REFERENCES users(id) ON DELETE CASCADE
) ENGINE=InnoDB COMMENT='App 设置云端备份';

CREATE TABLE IF NOT EXISTS team_return_packages (
  id                  BIGINT UNSIGNED NOT NULL AUTO_INCREMENT PRIMARY KEY,
  owner_user_id       BIGINT UNSIGNED NOT NULL COMMENT '团队老板用户 id',
  cloud_uid           VARCHAR(64) NOT NULL COMMENT '客户端生成的业务唯一键',
  creator_user_id     BIGINT UNSIGNED NULL,
  creator_phone       VARCHAR(20) NULL,
  creator_name        VARCHAR(64) NULL,
  tracking_no         VARCHAR(128) NOT NULL,
  carrier             VARCHAR(64)  NULL,
  package_count       INT NOT NULL DEFAULT 1,
  items_json          MEDIUMTEXT   NULL COMMENT 'JSON 数组：[{code,qty,name}]',
  remark              VARCHAR(500) NULL,
  is_handled          TINYINT NOT NULL DEFAULT 0,
  handled_at          DATETIME NULL,
  client_created_at   DATETIME NULL,
  client_updated_at   DATETIME NULL,
  deleted_at          DATETIME NULL,
  created_at          DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  updated_at          DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
  UNIQUE KEY uk_owner_uid (owner_user_id, cloud_uid),
  KEY idx_owner_created (owner_user_id, deleted_at, created_at),
  KEY idx_creator (creator_user_id),
  CONSTRAINT fk_team_rp_owner FOREIGN KEY (owner_user_id) REFERENCES users(id) ON DELETE CASCADE
) ENGINE=InnoDB COMMENT='团队退包登记（成员共享）';
