-- 店铺 Logo（Base64 JPEG，App 上传/拉取）
USE tukorder;

ALTER TABLE team_shop_settings
  ADD COLUMN logo_base64 MEDIUMTEXT NULL COMMENT '店铺 Logo Base64' AFTER footer;
