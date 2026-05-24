-- 团队 App 本地设置云端备份（客户、打印模版等）
USE tukorder;

CREATE TABLE IF NOT EXISTS team_app_prefs (
  owner_user_id BIGINT UNSIGNED NOT NULL PRIMARY KEY,
  prefs_json    MEDIUMTEXT   NOT NULL COMMENT 'JSON：客户、打印、蓝牙等',
  updated_at    DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
  CONSTRAINT fk_team_prefs_owner FOREIGN KEY (owner_user_id) REFERENCES users(id) ON DELETE CASCADE
) ENGINE=InnoDB COMMENT='App 设置云端备份';
